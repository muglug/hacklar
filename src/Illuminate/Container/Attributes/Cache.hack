namespace Illuminate\Container\Attributes;

use type Illuminate\Cache\{CacheManager, Repository};
use type Illuminate\Container\Container;

// The named cache store (or its memoized wrapper), from the container's
// cache manager.
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class Cache
    implements \Illuminate\Contracts\Container\ContextualAttribute<Repository> {
    public function __construct(
        public ?string $store = null,
        public bool $memo = false,
    ) {}

    public function resolve(Container $container): Repository {
        $cache = $container->make<CacheManager>();
        return $this->memo
            ? $cache->memo($this->store)
            : $cache->store($this->store);
    }
}
