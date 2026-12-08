namespace Illuminate\Contracts\Cache;

/**
 * Laravel's cache factory contract: a cache repository by store name, or
 * the default store for null. CacheManager implements it; the scheduler's
 * cache mutexes take it.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's cache factory contract; tests supply their own factories. */
interface Factory {
    public function store(?string $name = null): \Illuminate\Cache\Repository;
}
