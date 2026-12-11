namespace Illuminate\Cache;

use namespace HH\Lib\{C, Math, Vec};
use type Illuminate\Contracts\Cache\{CanFlushLocks, LockProvider};
use type Illuminate\Redis\RedisManager;

/**
 * Laravel's Redis store over the named connections of a RedisManager. The
 * connection's own prefix is applied to every key, as phpredis'
 * OPT_PREFIX does, ahead of the store prefix.
 *
 * Tags are RedisTaggedCache, whose entries are tracked in sorted sets
 * (RedisTagSet). currentTags() returns the tag names as a vec rather than
 * a LazyCollection.
 */
final class RedisStore
    extends TaggableStore
    implements
        \HackCompat\Cache\AddsItems,
        \HackCompat\Cache\ForgetsManyKeys,
        \HackCompat\Cache\WritesManyForever,
        CanFlushLocks,
        LockProvider {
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

    // Store multiple items in the cache indefinitely, pipelined on a single
    // server; returns each key's result.
    public async function foreverMany(
        dict<string, mixed> $values,
    ): Awaitable<dict<string, bool>> {
        $connection = $this->connection();
        if (C\count($values) < 2 || $connection->isCluster()) {
            $results = dict[];
            foreach ($values as $key => $value)
                $results[$key] = await $this->forever($key, $value);
            return $results;
        }
        $commands = vec[];
        foreach ($values as $key => $value)
            $commands[] = vec[
                'SET',
                $connection->prefixed($this->prefix.$key),
                $this->serialize($value),
            ];
        $replies = await $connection->pipeline($commands);
        $results = dict[];
        $i = 0;
        foreach ($values as $key => $_) {
            $results[$key] = ($replies[$i] ?? null) === 'OK';
            $i++;
        }
        return $results;
    }

    // Remove multiple items from the cache, pipelined on a single server;
    // returns whether each key was removed.
    public async function forgetManyKeys(
        vec<string> $keys,
    ): Awaitable<vec<bool>> {
        $connection = $this->connection();
        if (C\count($keys) < 2 || $connection->isCluster()) {
            $results = vec[];
            foreach ($keys as $key)
                $results[] = await $this->forget($key);
            return $results;
        }
        $replies = await $connection->pipeline(Vec\map(
            $keys,
            $key ==> vec['DEL', $connection->prefixed($this->prefix.$key)],
        ));
        return Vec\map($replies, $reply ==> $reply is int && $reply > 0);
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

    // Remove all expired tag set entries.
    public async function flushStaleTags(): Awaitable<void> {
        foreach (Vec\chunk(await $this->currentTags(), 1000) as $tags) {
            await $this->tags($tags)->flushStale();
        }
    }

    // Begin executing a new tags operation.
    <<__Override>>
    public function tags(TagNames $names, string ...$more): RedisTaggedCache {
        return new RedisTaggedCache(
            $this,
            new RedisTagSet($this, TaggableStore::tagNames($names, $more)),
        );
    }

    // Get all of the cache tags currently being used.
    protected async function currentTags(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $chunkSize = 1000,
    ): Awaitable<vec<string>> {
        $connection = $this->connection();
        $prefix = $connection->prefixed($this->getPrefix());
        $tags = keyset[];
        $cursor = '0';
        do {
            $scanResult = await $connection->request(vec[
                'SCAN',
                $cursor,
                'MATCH',
                $prefix.'tag:*:entries',
                'COUNT',
                (string)$chunkSize,
            ]);
            if (!($scanResult is vec<_>) || C\count($scanResult) !== 2) break;
            $cursor = (string)$scanResult[0];
            $chunk = $scanResult[1];
            if (!($chunk is vec<_>)) break;
            foreach ($chunk as $tagKey) {
                $name = \Illuminate\Support\Str::match(
                    '/^'.\preg_quote($prefix, '/').'tag:(.*):entries$/',
                    (string)$tagKey,
                );
                if ($name !== '') $tags[] = $name;
            }
        } while ($cursor !== '0');
        return vec($tags);
    }

    public function connection(): \Illuminate\Redis\Connections\Connection {
        return $this->redis->connection($this->connection);
    }

    public function lockConnection(): \Illuminate\Redis\Connections\Connection {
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
