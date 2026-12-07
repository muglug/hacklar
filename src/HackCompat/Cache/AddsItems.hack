namespace HackCompat\Cache;

/**
 * Stores with an atomic add. Laravel's Repository::add and CacheLock check
 * `method_exists($store, 'add')`; Hack checks for this interface instead.
 */
interface AddsItems extends \Illuminate\Contracts\Cache\Store {
    // Stores the item only when the key is missing or expired.
    public function add(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool>;
}
