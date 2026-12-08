namespace Illuminate\Redis\Limiters;

use namespace HH\Lib\Math;
use type Illuminate\Contracts\Redis\LimiterTimeoutException;

final class DurationLimiter {
    const string EVALUATE = <<<'LUA'
local key = KEYS[1]
local maximum = tonumber(ARGV[1])
local decay = tonumber(ARGV[2])
local acquire = ARGV[3] == '1'
local ttl = redis.call('PTTL', key)

if ttl == -2 then
  local now = redis.call('TIME')
  local reset = tonumber(now[1]) + decay
  -- Round up the deadline so its whole-second header covers the full TTL.
  if tonumber(now[2]) > 0 then reset = reset + 1 end
  if maximum <= 0 then
    return {0, reset, 0, decay}
  end
  if not acquire then
    return {1, reset, maximum, decay}
  end
  if decay > 0 then
    redis.call('HSET', key, 'count', 1, 'reset', reset)
    redis.call('EXPIRE', key, ARGV[2])
  end
  return {1, reset, maximum - 1, decay}
end

assert(ttl >= 0, 'Duration limiter key is missing an expiry')
local count
local allowed
if acquire then
  count = redis.call('HINCRBY', key, 'count', 1)
  allowed = count <= maximum
else
  count = tonumber(redis.call('HGET', key, 'count'))
  allowed = count < maximum
end

return {
  allowed and 1 or 0,
  tonumber(redis.call('HGET', key, 'reset')),
  math.max(0, maximum - count),
  math.ceil(ttl / 1000)
}
LUA;

    public int $decaysAt = 0;
    public int $remaining = 0;
    private int $retryAfter = 0;
    private string $key;

    public function __construct(
        private \Illuminate\Redis\Connections\Connection $redis,
        string $name,
        private int $maxLocks,
        private int $decay,
    ) {
        $this->key = $redis->key('duration-limiter', $name);
    }

    public async function block(
        int $timeout,
        int $sleep = 750,
    ): Awaitable<bool> {
        invariant(
            $sleep >= 0 && $sleep <= Math\int_div(\PHP_INT_MAX, 1000),
            'Limiter sleep must be nonnegative and fit in microseconds',
        );
        $started = (float)\microtime(true);
        while (true) {
            $acquired = await $this->acquire();
            if ($acquired) return true;
            if ((float)\microtime(true) - $started >= (float)$timeout)
                throw new LimiterTimeoutException();
            await \HH\Asio\usleep($sleep * 1000);
        }
    }

    public async function blockWith<T>(
        int $timeout,
        (function(): Awaitable<T>) $callback,
        int $sleep = 750,
    ): Awaitable<T> {
        await $this->block($timeout, $sleep);
        return await $callback();
    }

    public function acquire(): Awaitable<bool> {
        return $this->evaluate(true);
    }

    public async function tooManyAttempts(): Awaitable<bool> {
        return !(await $this->evaluate(false));
    }

    public function retryAfter(): int {
        return $this->retryAfter;
    }

    public async function clear(): Awaitable<void> {
        await $this->redis->command(vec['DEL', $this->key]);
    }

    private async function evaluate(bool $acquire): Awaitable<bool> {
        $values = await $this->redis->request(vec[
            'EVAL',
            self::EVALUATE,
            '1',
            $this->key,
            (string)$this->maxLocks,
            (string)\HH\Lib\Math\maxva(0, $this->decay),
            $acquire ? '1' : '0',
        ]);
        invariant(
            $values is vec<_> && \HH\Lib\C\count($values) === 4,
            'Invalid duration limiter reply',
        );
        $this->decaysAt = $values[1] as int;
        $this->remaining = $values[2] as int;
        $this->retryAfter = $values[3] as int;
        return ($values[0] as int) === 1;
    }
}
