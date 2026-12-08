namespace Illuminate\Cache;

/**
 * Laravel's Illuminate\Cache\ApcWrapper. HHVM's built-in APC stands in
 * for the APCu extension: apc_fetch, apc_inc and apc_dec report success
 * through an inout argument, and a missing key increments to false as
 * apcu_inc does.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's wrapper is extensible. */
class ApcWrapper {
    // Get an item from the cache.
    public function get(string $key): mixed {
        $success = false;
        $fetchedValue = \apc_fetch($key, inout $success);
        return $success === true ? $fetchedValue : null;
    }

    // Store an item in the cache.
    public function put(string $key, mixed $value, int $seconds): bool {
        return \apc_store($key, $value, $seconds) === true;
    }

    // Increment the value of an item in the cache.
    public function increment(string $key, int $value): \Hacklar\CacheCounter {
        $success = false;
        $result = \apc_inc($key, $value, inout $success);
        return $success === true && $result is int ? $result : false;
    }

    // Decrement the value of an item in the cache.
    public function decrement(string $key, int $value): \Hacklar\CacheCounter {
        $success = false;
        $result = \apc_dec($key, $value, inout $success);
        return $success === true && $result is int ? $result : false;
    }

    // Remove an item from the cache.
    public function delete(string $key): bool {
        return \apc_delete($key) === true;
    }

    // Remove all items from the cache.
    public function flush(): bool {
        return \apc_clear_cache();
    }
}
