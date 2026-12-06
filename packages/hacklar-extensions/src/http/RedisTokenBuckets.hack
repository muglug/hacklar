namespace Hacklar;

use namespace HH\Lib\{C, Str, Vec};
abstract final class RedisTokenBuckets {
    const string EVALUATE = <<<'LUA'
local max_exact = 9007199254740991
local max_buckets = 32

local function integer(text, minimum, maximum)
  assert(type(text) == 'string' and #text <= 16 and string.match(text, '^%d+$'), 'Invalid rate bucket integer')
  local number = tonumber(text)
  assert(number >= minimum and number <= maximum, 'Rate bucket integer out of range')
  return number
end

local function ceil_div(value, unit)
  if value == 0 then return 0 end
  return math.floor((value - 1) / unit) + 1
end

local function ceil_sum(first, second, unit)
  return math.floor(first / unit) + math.floor(second / unit) +
    ceil_div((first % unit) + (second % unit), unit)
end

local function decimal(number)
  return string.format('%.0f', number)
end

local now = integer(ARGV[1], 0, max_exact)
assert(ARGV[2] == '0' or ARGV[2] == '1', 'Invalid rate bucket action')
local count = integer(ARGV[3], 1, max_buckets)
assert(#KEYS == 1 and #ARGV == 3 + 3 * count, 'Invalid rate bucket group')

local stored = redis.call('GET', KEYS[1])
local values
local last = now
if stored then
  assert(#stored <= 20 * (count + 1), 'Invalid rate bucket state')
  values = cjson.decode(stored)
  assert(type(values) == 'table' and #values == count + 1, 'Invalid rate bucket state')
  last = integer(values[1], 0, max_exact)
end

local anchor = math.max(now, last)
local elapsed = anchor - last
local gap = anchor - now
local credit = {}
local maxima = {}
local periods = {}
local longest = 0
local blocked_for = 0

for i = 1, count do
  local index = 3 * i + 1
  local maximum = integer(ARGV[index], 1, max_exact)
  local period = integer(ARGV[index + 1], 1, math.floor(max_exact / maximum))
  local capacity = integer(ARGV[index + 2], 1, max_exact)
  assert(capacity == maximum * period, 'Invalid rate bucket capacity')
  if i > 1 then
    assert(maxima[i - 1] < maximum or (maxima[i - 1] == maximum and periods[i - 1] < period), 'Invalid rate bucket order')
  end
  local available = capacity
  if values then
    available = integer(values[i + 1], 0, capacity)
    local need = capacity - available
    if elapsed >= ceil_div(need, maximum) then
      available = capacity
    else
      available = available + elapsed * maximum
    end
  end
  if available < period then
    blocked_for = math.max(blocked_for, ceil_div(period - available, maximum))
  end
  credit[i] = available
  maxima[i] = maximum
  periods[i] = period
  longest = math.max(longest, period)
end

local spending = ARGV[2] == '1' and blocked_for == 0
local limit = max_exact
local remaining = max_exact
for i = 1, count do
  if spending then credit[i] = credit[i] - periods[i] end
  local whole = math.floor(credit[i] / periods[i])
  if whole < remaining or (whole == remaining and maxima[i] < limit) then
    limit = maxima[i]
    remaining = whole
  end
end

local retry = 0
if blocked_for > 0 then retry = ceil_sum(gap, blocked_for, 1000000) end
local reply = {limit, remaining, retry}
if spending then
  local encoded = {decimal(anchor)}
  reply[4] = anchor
  for i = 1, count do
    encoded[i + 1] = decimal(credit[i])
    reply[i + 4] = credit[i]
  end
  -- Allow for \Hacklar\Redis rounding its wall clock down to milliseconds.
  local expiry = ceil_sum(gap, longest, 1000) + 1
  redis.call('SET', KEYS[1], cjson.encode(encoded), 'PX', decimal(expiry))
end
return reply
LUA;

    public static async function evaluate(
        \Hacklar\Redis $redis,
        string $id,
        vec<\Hacklar\TokenBucketSpec> $specs,
        int $now,
        bool $consume,
    ): Awaitable<\Hacklar\TokenBucketDecision> {
        $count = C\count($specs);
        invariant(
            $count > 0 && $count <= 32,
            'Invalid Redis rate bucket group',
        );
        invariant(
            $now >= 0 && $now <= \Hacklar\TokenBucketMath::MAX_EXACT,
            'Invalid Redis rate bucket time',
        );
        $args = vec[
            'EVAL',
            self::EVALUATE,
            '1',
            self::key($redis, $id),
            (string)$now,
            $consume ? '1' : '0',
            (string)$count,
        ];
        foreach ($specs as $spec) {
            $args[] = (string)$spec['maximum'];
            $args[] = (string)$spec['period'];
            $args[] = (string)$spec['capacity'];
        }
        $reply = (await $redis->request($args)) as vec<_>;
        $size = C\count($reply);
        invariant(
            $size === 3 || ($consume && $size === $count + 4),
            'Invalid Redis rate bucket response',
        );
        $next = null;
        if ($size > 3) {
            $next = shape(
                'credits' =>
                    Vec\map(Vec\drop($reply, 4), $value ==> $value as int),
                'updated_at' => ($reply[3] ?? null) as int,
            );
        }
        return shape(
            'maximum' => ($reply[0] ?? null) as int,
            'remaining' => ($reply[1] ?? null) as int,
            'retry_after' => ($reply[2] ?? null) as int,
            'next' => $next,
        );
    }

    public static async function clear(
        \Hacklar\Redis $redis,
        string $id,
    ): Awaitable<void> {
        await $redis->command(vec['DEL', self::key($redis, $id)]);
    }

    private static function key(\Hacklar\Redis $redis, string $id): string {
        invariant(
            $id !== '' && Str\length($id) <= 64,
            'Invalid Redis rate bucket id',
        );
        return $redis->key('rate-buckets', $id);
    }
}
