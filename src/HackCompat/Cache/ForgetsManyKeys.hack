namespace HackCompat\Cache;

/**
 * Stores that remove many items in batches. Laravel's
 * Repository::deleteMultiple checks `method_exists($store, 'forgetManyKeys')`;
 * Hack checks for this interface instead.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Stands in for Laravel's method_exists probe for forgetManyKeys. */
interface ForgetsManyKeys extends \Illuminate\Contracts\Cache\Store {
    // Removes the items; the result per key, in the given order.
    public function forgetManyKeys(vec<string> $keys): Awaitable<vec<bool>>;
}
