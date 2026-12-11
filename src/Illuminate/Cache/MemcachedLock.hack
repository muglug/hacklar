namespace Illuminate\Cache;

/**
 * Laravel's MemcachedLock: a lock held by adding the owner under the
 * lock's name. HHVM's memcached extension has no GET_EXTENDED flag, so
 * refresh() reads the CAS token with getWithCasToken() before the
 * compare-and-swap. Expiries over ten days are Unix timestamps, as
 * memcached reads them.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's lock is extensible. */
class MemcachedLock extends Lock {
    // Create a new lock instance.
    public function __construct(
        protected \Memcached $memcached,
        string $name,
        int $seconds,
        ?string $owner = null,
        ?\Hacklar\Clock $clock = null,
    ) {
        parent::__construct($name, $seconds, $owner);
        $this->clock = $clock;
    }

    // Attempt to acquire the lock.
    public async function acquire(): Awaitable<bool> {
        return $this->memcached->add(
            $this->name,
            $this->owner,
            $this->calculateExpiration($this->seconds),
        );
    }

    // Refresh the lock's expiration if it is still owned by this process.
    <<__Override>>
    public async function refresh(?int $seconds = null): Awaitable<bool> {
        $seconds ??= $this->seconds;
        $cas = null;
        $value =
            $this->memcached->getWithCasToken($this->name, null, inout $cas);
        if (
            $this->memcached->getResultCode() !== \Memcached::RES_SUCCESS ||
            $value !== $this->owner ||
            !($cas is num)
        )
            return false;
        return $this->memcached->cas(
            (float)$cas,
            $this->name,
            $this->owner,
            $this->calculateExpiration($seconds),
        );
    }

    // Release the lock.
    public async function release(): Awaitable<bool> {
        if (await $this->isOwnedByCurrentProcess())
            return $this->memcached->delete($this->name);
        return false;
    }

    // Releases this lock in disregard of ownership.
    public async function forceRelease(): Awaitable<void> {
        $this->memcached->delete($this->name);
    }

    // Returns the owner value written into the driver for this lock.
    protected async function getCurrentOwner(): Awaitable<?string> {
        $owner = $this->memcached->get($this->name);
        return $this->memcached->getResultCode() === \Memcached::RES_SUCCESS &&
            $owner is string
            ? $owner
            : null;
    }

    // Get the expiration time for the lock: memcached reads expiries over
    // ten days as Unix timestamps.
    protected function calculateExpiration(int $seconds): int {
        return $seconds > 60 * 60 * 24 * 10
            ? $this->availableAt($seconds)
            : $seconds;
    }
}
