namespace Illuminate\Cache;

use namespace HH\Lib\{C, Math, Regex};
use type Illuminate\Cache\RateLimiting\Limit;
use type Illuminate\Http\Response;

case type Decay = int | \DateInterval | \DateTime | \DateTimeImmutable;

case type LimiterResult = null
    | Limit
    | vec<Limit>
    | dict<arraykey, Limit>
    | Response;
type LimiterCallback = (function(mixed...): LimiterResult);

final class RateLimiter {
    use \Illuminate\Support\InteractsWithTime;
    private dict<string, LimiterCallback> $limiters = dict[];

    public function __construct(
        private \Illuminate\Contracts\Cache\Store $cache,
        private ?\Hacklar\Clock $clock = null,
    ) {}

    public function for(arraykey $name, LimiterCallback $callback): this {
        $this->limiters[$this->resolveLimiterName($name)] = $callback;
        return $this;
    }

    public function limiter(arraykey $name): ?LimiterCallback {
        $limiter = $this->limiters[$this->resolveLimiterName($name)] ?? null;
        if ($limiter is null) return null;

        return (mixed ...$args) ==> {
            $result = $limiter(...$args);
            if ($result is vec<_> || $result is dict<_, _>) {
                $seen = vec[];
                $duplicates = vec[];
                foreach ($result as $limit) {
                    $key = $limit->key;
                    if (
                        C\any(
                            $seen,
                            $seenKey ==> self::keysMatch($seenKey, $key),
                        )
                    ) {
                        $duplicates[] = $key;
                    } else {
                        $seen[] = $key;
                    }
                }
                foreach ($result as $limit) {
                    if (
                        C\any(
                            $duplicates,
                            $key ==> self::keysMatch($key, $limit->key),
                        )
                    ) {
                        $limit->key = $limit->fallbackKey();
                    }
                }
            }
            return $result;
        };
    }

    private function resolveLimiterName(arraykey $name): string {
        return (string)$name;
    }

    private static function keysMatch(arraykey $left, arraykey $right): bool {
        return $left === $right ||
            (\is_numeric($left) && \is_numeric($right) && $left == $right);
    }

    public async function attempt(
        string $key,
        int $maxAttempts,
        (function(): Awaitable<mixed>) $callback,
        Decay $decaySeconds = 60,
    ): Awaitable<mixed> {
        if (await $this->tooManyAttempts($key, $maxAttempts)) return false;
        $result = (await $callback()) ?? true;
        await $this->hit($key, $decaySeconds);
        return $result;
    }

    public async function tooManyAttempts(
        string $key,
        int $maxAttempts,
    ): Awaitable<bool> {
        if (await $this->attempts($key) >= $maxAttempts) {
            if (
                await $this->cache
                    ->get($this->cleanRateLimiterKey($key).':timer') is nonnull
            )
                return true;
            await $this->resetAttempts($key);
        }
        return false;
    }

    public function hit(string $key, Decay $decaySeconds = 60): Awaitable<int> {
        return $this->increment($key, $decaySeconds);
    }

    public async function increment(
        string $key,
        Decay $decaySeconds = 60,
        int $amount = 1,
    ): Awaitable<int> {
        $key = $this->cleanRateLimiterKey($key);
        $now = $this->currentTime();
        $seconds = $decaySeconds is \DateInterval
            ? (new \DateTimeImmutable('@'.(string)$now))->add($decaySeconds)
                ->getTimestamp() -
            $now
            : (
                $decaySeconds is \DateTimeInterface
                    ? Math\maxva(0, (int)$decaySeconds->getTimestamp() - $now)
                    : $decaySeconds
            );
        await $this->cache->add($key.':timer', $now + $seconds, $seconds);
        $added = await $this->cache->add($key, 0, $seconds);
        $hits = (int)(await $this->cache->increment($key, $amount));
        if (!$added && $hits === $amount)
            await $this->cache->put($key, $amount, $seconds);
        return $hits;
    }

    public function decrement(
        string $key,
        Decay $decaySeconds = 60,
        int $amount = 1,
    ): Awaitable<int> {
        return $this->increment($key, $decaySeconds, -$amount);
    }

    public async function attempts(string $key): Awaitable<int> {
        return (int)(await $this->cache->get($this->cleanRateLimiterKey($key)));
    }

    public function resetAttempts(string $key): Awaitable<bool> {
        return $this->cache->forget($this->cleanRateLimiterKey($key));
    }

    public async function remaining(
        string $key,
        int $maxAttempts,
    ): Awaitable<int> {
        return Math\maxva(0, $maxAttempts - await $this->attempts($key));
    }

    public function retriesLeft(string $key, int $maxAttempts): Awaitable<int> {
        return $this->remaining($key, $maxAttempts);
    }

    public async function clear(string $key): Awaitable<void> {
        $key = $this->cleanRateLimiterKey($key);
        await $this->resetAttempts($key);
        await $this->cache->forget($key.':timer');
    }

    public async function availableIn(string $key): Awaitable<int> {
        $expiry = (int)(
            await $this->cache->get($this->cleanRateLimiterKey($key).':timer')
        );
        return Math\maxva(0, $expiry - $this->currentTime());
    }

    public function currentTime(): int {
        return $this->clock?->timestamp() ?? \time();
    }

    public function cleanRateLimiterKey(string $key): string {
        return Regex\replace(\htmlentities($key), re'/&([a-z])[a-z]+;/i', '$1');
    }
}
