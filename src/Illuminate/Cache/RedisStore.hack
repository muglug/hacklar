namespace Illuminate\Cache;

use namespace HH\Lib\{C, Math, Vec};
use type Illuminate\Contracts\Cache\{CanFlushLocks, LockProvider};
use type Illuminate\Redis\RedisManager;

/**
 * Laravel's Redis store over the named connections of a RedisManager. The
 * connection's own prefix is applied to every key, as phpredis'
 * OPT_PREFIX does, ahead of the store prefix.
 *
 * Tags use the generic TaggedCache namespaces; Laravel's RedisTaggedCache
 * (tag entry sets flushed with a Lua scan) is not ported.
 */
final class RedisStore
    extends TaggableStore
    implements \HackCompat\Cache\AddsItems, CanFlushLocks, LockProvider {
    protected string $prefix = '';
    protected string $connection = 'default';
    protected ?string $lockConnection = null;

    public function __construct(
        protected RedisManager $redis,
        ?string $prefix = '',
        string $connection = 'default',
    ) {
        $this->setPrefix($prefix);
        $this->setConnection($connection);
    }

    public async function get(string $key): Awaitable<mixed> {
        $connection = $this->connection();
        $value = await $connection->command(
            vec['GET', $connection->prefixed($this->prefix.$key)],
        );
        return $value is null ? null : $this->unserialize((string)$value);
    }

    public async function many(
        vec<string> $keys,
    ): Awaitable<dict<string, mixed>> {
        if (C\is_empty($keys)) return dict[];
        $connection = $this->connection();
        // A cluster cannot read keys that hash to different slots at once.
        if ($connection->isCluster()) return await $this->manyOneByOne($keys);
        $values = await $connection->request(Vec\concat(
            vec['MGET'],
            Vec\map($keys, $key ==> $connection->prefixed($this->prefix.$key)),
        ));
        invariant($values is vec<_>, 'Unexpected MGET reply');
        $results = dict[];
        foreach ($values as $index => $value) {
            $results[$keys[$index]] =
                $value is null ? null : $this->unserialize((string)$value);
        }
        return $results;
    }

    public async function put(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        $connection = $this->connection();
        return await $connection->command(vec[
            'SETEX',
            $connection->prefixed($this->prefix.$key),
            (string)Math\maxva(1, $seconds),
            $this->serialize($value),
        ]) ===
            'OK';
    }

    public async function putMany(
        dict<string, mixed> $values,
        int $seconds,
    ): Awaitable<bool> {
        $connection = $this->connection();
        // A cluster cannot write keys that hash to different slots at once.
        if ($connection->isCluster())
            return await $this->putManyOneByOne($values, $seconds);
        if (C\is_empty($values)) return false;
        $commands = vec[];
        foreach ($values as $key => $value) {
            $commands[] = vec[
                'SETEX',
                $connection->prefixed($this->prefix.$key),
                (string)Math\maxva(1, $seconds),
                $this->serialize($value),
            ];
        }
        $results = await $connection->pipeline($commands, true);
        return !C\is_empty($results) && C\every($results, $r ==> $r === 'OK');
    }

    public async function add(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        $connection = $this->connection();
        return await $connection->command(vec[
            'EVAL',
            LuaScripts::add(),
            '1',
            $connection->prefixed($this->prefix.$key),
            $this->serialize($value),
            (string)Math\maxva(1, $seconds),
        ]) ===
            'OK';
    }

    public async function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        $connection = $this->connection();
        return \Hacklar\Value::integer(await $connection->command(vec[
            'INCRBY',
            $connection->prefixed($this->prefix.$key),
            (string)$value,
        ]));
    }

    public async function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        $connection = $this->connection();
        return \Hacklar\Value::integer(await $connection->command(vec[
            'DECRBY',
            $connection->prefixed($this->prefix.$key),
            (string)$value,
        ]));
    }

    public async function forever(string $key, mixed $value): Awaitable<bool> {
        $connection = $this->connection();
        return await $connection->command(vec[
            'SET',
            $connection->prefixed($this->prefix.$key),
            $this->serialize($value),
        ]) ===
            'OK';
    }

    public function lock(
        string $name,
        int $seconds = 0,
        ?string $owner = null,
    ): RedisLock {
        return new RedisLock(
            $this->lockConnection(),
            $this->prefix.$name,
            $seconds,
            $owner,
        );
    }

    public function restoreLock(string $name, string $owner): RedisLock {
        return $this->lock($name, 0, $owner);
    }

    public async function touch(string $key, int $seconds): Awaitable<bool> {
        $connection = $this->connection();
        return await $connection->command(vec[
            'EXPIRE',
            $connection->prefixed($this->getPrefix().$key),
            (string)Math\maxva(1, $seconds),
        ]) ===
            1;
    }

    public async function forget(string $key): Awaitable<bool> {
        $connection = $this->connection();
        $deleted = await $connection->command(
            vec['DEL', $connection->prefixed($this->prefix.$key)],
        );
        return $deleted is int && $deleted > 0;
    }

    public async function flush(): Awaitable<bool> {
        await $this->connection()->command(vec['FLUSHDB']);
        return true;
    }

    public async function flushLocks(): Awaitable<bool> {
        if (!$this->hasSeparateLockStore()) {
            throw new \RuntimeException(
                'Flushing locks is only supported when the lock store is separate from the cache store.',
            );
        }
        await $this->lockConnection()->command(vec['FLUSHDB']);
        return true;
    }

    public function connection(): \Hacklar\Redis {
        return $this->redis->connection($this->connection);
    }

    public function lockConnection(): \Hacklar\Redis {
        return $this->redis
            ->connection($this->lockConnection ?? $this->connection);
    }

    public function setConnection(string $connection): void {
        $this->connection = $connection;
    }

    public function setLockConnection(string $connection): this {
        $this->lockConnection = $connection;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getRedis(): RedisManager {
        return $this->redis;
    }

    public function getPrefix(): string {
        return $this->prefix;
    }

    public function setPrefix(?string $prefix): void {
        $this->prefix = $prefix ?? '';
    }

    // Finite numbers are stored as plain strings so INCRBY can use them.
    protected function serialize(mixed $value): string {
        if (
            (($value is int || $value is float) && \is_finite((float)$value)) ||
            (
                $value is string &&
                \is_numeric($value) &&
                \is_finite((float)$value)
            )
        ) {
            return (string)$value;
        }
        return \serialize($value);
    }

    protected function unserialize(string $value): mixed {
        if (\is_numeric($value)) return $value;
        return \unserialize($value);
    }

    // Laravel's RetrievesMultipleKeys::many, for cluster connections.
    private async function manyOneByOne(
        vec<string> $keys,
    ): Awaitable<dict<string, mixed>> {
        $return = dict[];
        foreach ($keys as $key) {
            $return[$key] = await $this->get($key);
        }
        return $return;
    }

    // Laravel's RetrievesMultipleKeys::putMany, for cluster connections.
    private async function putManyOneByOne(
        dict<string, mixed> $values,
        int $seconds,
    ): Awaitable<bool> {
        $manyResult = null;
        foreach ($values as $key => $value) {
            $result = await $this->put($key, $value, $seconds);
            $manyResult =
                $manyResult is null ? $result : $result && $manyResult;
        }
        return $manyResult ?? false;
    }

    public function hasSeparateLockStore(): bool {
        return $this->lockConnection !== $this->connection;
    }
}
