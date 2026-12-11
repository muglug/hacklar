namespace HackCompat\Cache;

/**
 * Stores that write many items forever in batches. Laravel's
 * Repository::putManyForever checks `method_exists($store, 'foreverMany')`;
 * Hack checks for this interface instead.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Stands in for Laravel's method_exists probe for foreverMany. */
interface WritesManyForever extends \Illuminate\Contracts\Cache\Store {
    // Stores the items indefinitely; the result per item key.
    public function foreverMany(
        dict<string, mixed> $values,
    ): Awaitable<dict<string, bool>>;
}
