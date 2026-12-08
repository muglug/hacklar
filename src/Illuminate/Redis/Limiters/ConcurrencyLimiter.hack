namespace Illuminate\Redis\Limiters;

use namespace HH\Lib\{C, Math, Vec};
use type Illuminate\Contracts\Redis\LimiterTimeoutException;
use type Illuminate\Redis\Connections\Connection;

/**
 * Laravel's Illuminate\Redis\Limiters\ConcurrencyLimiter: up to $maxLocks
 * callbacks run at once, each slot a Redis key held for at most
 * $releaseAfter seconds. The callback is required, so block() returns its
 * result; Laravel's callback-less block() returning true is acquire()
 * followed by an immediate release here.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's limiter is extensible. */
class ConcurrencyLimiter {
    // The key prefix, with a cluster hash tag when needed.
    protected ?string $prefix = null;

    // Create a new concurrency limiter instance.
    public function __construct(
        protected Connection $redis,
        protected string $name,
        protected int $maxLocks,
        protected int $releaseAfter,
    ) {}

    // Attempt to acquire the lock for the given number of seconds, then
    // run the callback and release the slot.
    public async function block<T>(
        int $timeout,
        (function(): Awaitable<T>) $callback,
        int $sleep = 250,
    ): Awaitable<T> {
        invariant(
            $sleep >= 0 && $sleep <= Math\int_div(\PHP_INT_MAX, 1000),
            'Limiter sleep must be nonnegative and fit in microseconds',
        );
        $starting = \time();
        $id = \Illuminate\Support\Str::random(20);
        $slot = await $this->acquire($id);
        while ($slot is null) {
            if (\time() - $timeout >= $starting)
                throw new LimiterTimeoutException();
            await \HH\Asio\usleep($sleep * 1000);
            $slot = await $this->acquire($id);
        }
        try {
            return await $callback();
        } finally {
            await $this->release($slot, $id);
        }
    }

    // Attempt to acquire a slot; the slot's key, or null when all are
    // taken.
    protected async function acquire(string $id): Awaitable<?string> {
        $prefix = $this->getPrefix();
        $slots = Vec\map(
            Vec\range(1, $this->maxLocks),
            $i ==> $this->redis->prefixed($prefix.(string)$i),
        );
        $slot = await $this->redis->command(Vec\concat(
            vec['EVAL', $this->lockScript(), (string)C\count($slots)],
            $slots,
            vec[
                $this->redis->prefixed($prefix),
                (string)$this->releaseAfter,
                $id,
            ],
        ));
        return $slot is string ? $slot : null;
    }

    // Get the Lua script for acquiring a lock.
    protected function lockScript(): string {
        return <<<'LUA'
for index, value in pairs(redis.call('mget', unpack(KEYS))) do
    if not value then
        redis.call('set', KEYS[index], ARGV[3], "EX", ARGV[2])
        return ARGV[1]..index
    end
end
LUA;
    }

    // Release the lock.
    protected async function release(string $key, string $id): Awaitable<void> {
        await $this->redis
            ->command(vec['EVAL', $this->releaseScript(), '1', $key, $id]);
    }

    // Get the Lua script to atomically release a lock.
    protected function releaseScript(): string {
        return <<<'LUA'
if redis.call('get', KEYS[1]) == ARGV[1]
then
    return redis.call('del', KEYS[1])
else
    return 0
end
LUA;
    }

    // Get the key prefix, hash-tagged on a cluster so every slot shares one
    // hash slot.
    protected function getPrefix(): string {
        $prefix = $this->prefix;
        if ($prefix is null) {
            $prefix = $this->redis->isCluster() &&
                !Connection::hasHashTag($this->name)
                ? '{'.$this->name.'}'
                : $this->name;
            $this->prefix = $prefix;
        }
        return $prefix;
    }
}
