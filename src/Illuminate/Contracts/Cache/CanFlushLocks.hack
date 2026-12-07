namespace Illuminate\Contracts\Cache;

interface CanFlushLocks {
    // Removes every lock, held or expired.
    public function flushLocks(): Awaitable<bool>;

    // Whether locks are kept apart from cache items, so flushing them
    // leaves the items alone.
    public function hasSeparateLockStore(): bool;
}
