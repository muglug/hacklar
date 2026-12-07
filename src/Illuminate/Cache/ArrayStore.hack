namespace Illuminate\Cache;

use namespace HH\Lib\{C, Math};
use type Illuminate\Contracts\Cache\{CanFlushLocks, LockProvider};

type ArrayStoreItem = shape('value' => mixed, 'expiresAt' => float);
type ArrayStoreLock = shape('owner' => string, 'expiresAt' => ?float);

/**
 * Laravel's in-memory store. Expiry is kept in seconds with millisecond
 * precision, as Carbon's getPreciseTimestamp(3) gives; 0.0 never expires.
 * A frozen Hacklar\Clock stands in for Carbon's test clock.
 */
final class ArrayStore
    extends TaggableStore
    implements CanFlushLocks, LockProvider {
    use RetrievesMultipleKeys;

    protected dict<string, ArrayStoreItem> $storage = dict[];
    public dict<string, ArrayStoreLock> $locks = dict[];

    public function __construct(
        protected bool $serializesValues = false,
        protected ?\Hacklar\Clock $clock = null,
    ) {}

    // Every item; values are unserialized unless $unserialize is false.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function all(
        bool $unserialize = true,
    ): dict<string, ArrayStoreItem> {
        if (!$unserialize || !$this->serializesValues) return $this->storage;
        $storage = dict[];
        foreach ($this->storage as $key => $data) {
            $storage[$key] = shape(
                'value' => \unserialize($data['value'] as string),
                'expiresAt' => $data['expiresAt'],
            );
        }
        return $storage;
    }

    public async function get(string $key): Awaitable<mixed> {
        $item = $this->storage[$key] ?? null;
        if ($item is null) return null;
        $expiresAt = $item['expiresAt'];
        if ($expiresAt !== 0.0 && $this->preciseTime() >= $expiresAt) {
            await $this->forget($key);
            return null;
        }
        return $this->serializesValues
            ? \unserialize($item['value'] as string)
            : $item['value'];
    }

    public async function put(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        $this->storage[$key] = shape(
            'value' => $this->serializesValues ? \serialize($value) : $value,
            'expiresAt' => $this->calculateExpiration($seconds),
        );
        return true;
    }

    public async function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        $existing = await $this->get($key);
        if ($existing is nonnull) {
            $incremented = self::toInteger($existing) + $value;
            $this->storage[$key]['value'] = $this->serializesValues
                ? \serialize($incremented)
                : $incremented;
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
        $key = $this->getPrefix().$key;
        $item = $this->storage[$key] ?? null;
        if ($item is null) return false;
        $expiresAt = $item['expiresAt'];
        if ($expiresAt !== 0.0 && $this->preciseTime() >= $expiresAt) {
            await $this->forget($key);
            return false;
        }
        $item['expiresAt'] = $this->calculateExpiration($seconds);
        $this->storage[$key] = $item;
        return true;
    }

    public async function forget(string $key): Awaitable<bool> {
        if (C\contains_key($this->storage, $key)) {
            unset($this->storage[$key]);
            return true;
        }
        return false;
    }

    public async function flush(): Awaitable<bool> {
        $this->storage = dict[];
        return true;
    }

    public async function flushLocks(): Awaitable<bool> {
        if (!$this->hasSeparateLockStore()) {
            throw new \RuntimeException(
                'Flushing locks is only supported when the lock store is separate from the cache store.',
            );
        }
        $this->locks = dict[];
        return true;
    }

    public function getPrefix(): string {
        return '';
    }

    protected function calculateExpiration(int $seconds): float {
        return $this->toTimestamp($seconds);
    }

    protected function toTimestamp(int $seconds): float {
        return $seconds > 0 ? $this->preciseTime() + (float)$seconds : 0.0;
    }

    // The current time in seconds to the millisecond.
    public function preciseTime(): float {
        $now = $this->clock?->preciseTimestamp() ?? (float)\microtime(true);
        return Math\floor($now * 1000.0) / 1000.0;
    }

    public function lock(
        string $name,
        int $seconds = 0,
        ?string $owner = null,
    ): ArrayLock {
        return new ArrayLock($this, $name, $seconds, $owner);
    }

    public function restoreLock(string $name, string $owner): ArrayLock {
        return $this->lock($name, 0, $owner);
    }

    public function hasSeparateLockStore(): bool {
        return true;
    }

    // PHP's (int) cast: numeric prefixes count, anything else is 0.
    public static function toInteger(mixed $value): int {
        if ($value is int) return $value;
        if ($value is float) return (int)$value;
        if ($value is bool) return $value ? 1 : 0;
        if ($value is string) return (int)$value;
        return 0;
    }
}
