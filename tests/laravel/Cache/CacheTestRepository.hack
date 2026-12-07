namespace Hacklar\Test\Laravel\Cache;

use type Illuminate\Cache\{ArrayStore, Repository};

// Laravel's cache tests use an ArrayStore repository. Pass a frozen clock
// where Laravel's test moves Carbon's test clock.
function fresh_cache_repository(?\Hacklar\Clock $clock = null): Repository {
    return new Repository(new ArrayStore(false, $clock));
}
