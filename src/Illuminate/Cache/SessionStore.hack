namespace Illuminate\Cache;

use namespace HH\Lib\Math;
use type Illuminate\Contracts\Cache\Store;
use type Illuminate\Session\Store as Session;

/**
 * Laravel's session-backed store: items live in the session under $key,
 * each as its value and an expiry in seconds to the millisecond (0 never
 * expires). A frozen Hacklar\Clock stands in for Carbon's test clock.
 */
final class SessionStore implements Store {
    use RetrievesMultipleKeys;

    public function __construct(
        public Session $session,
        public string $key = '_cache',
        protected ?\Hacklar\Clock $clock = null,
    ) {}

    // Every item in the session cache.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function all(): mixed {
        return $this->session->get($this->key, dict[]);
    }

    public async function get(string $key): Awaitable<mixed> {
        if (!$this->session->exists($this->itemKey($key))) return null;
        $item = $this->session->get($this->itemKey($key));
        $expiresAt =
            $item is KeyedContainer<_, _> ? $item['expiresAt'] ?? 0.0 : 0.0;
        if ($this->isExpired($expiresAt)) {
            await $this->forget($key);
            return null;
        }
        return $item is KeyedContainer<_, _> ? $item['value'] ?? null : null;
    }

    protected function isExpired(mixed $expiresAt): bool {
        $expiresAt = $expiresAt is num ? (float)$expiresAt : 0.0;
        return $expiresAt !== 0.0 && $this->preciseTime() >= $expiresAt;
    }

    public async function put(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        $this->session->put(
            $this->itemKey($key),
            dict[
                'value' => $value,
                'expiresAt' => $this->toTimestamp($seconds),
            ],
        );
        return true;
    }

    protected function toTimestamp(int $seconds): float {
        return $seconds > 0 ? $this->preciseTime() + (float)$seconds : 0.0;
    }

    public async function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        $existing = await $this->get($key);
        if ($existing is nonnull) {
            $incremented = ArrayStore::toInteger($existing) + $value;
            $this->session->put($this->itemKey($key.'.value'), $incremented);
            return $incremented;
        }
        await $this->forever($key, $value);
        return $value;
    }

    public function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return $this->increment($key, $value * -1);
    }

    public function forever(string $key, mixed $value): Awaitable<bool> {
        return $this->put($key, $value, 0);
    }

    public async function touch(string $key, int $seconds): Awaitable<bool> {
        $value = await $this->get($key);
        if ($value is null) return false;
        await $this->put($key, $value, $seconds);
        return true;
    }

    public async function forget(string $key): Awaitable<bool> {
        if ($this->session->exists($this->itemKey($key))) {
            $this->session->forget($this->itemKey($key));
            return true;
        }
        return false;
    }

    public async function flush(): Awaitable<bool> {
        $this->session->put($this->key, dict[]);
        return true;
    }

    public function itemKey(string $key): string {
        return $this->key.'.'.$key;
    }

    public function getPrefix(): string {
        return '';
    }

    // The current time in seconds to the millisecond.
    private function preciseTime(): float {
        $now = $this->clock?->preciseTimestamp() ?? (float)\microtime(true);
        return Math\floor($now * 1000.0) / 1000.0;
    }
}
