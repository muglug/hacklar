namespace Hacklar\Test\Laravel\Integration\Cache;

use type Illuminate\Cache\{ArrayStore, Repository};

/**
 * Port of laravel/framework tests/Integration/Cache/ArrayCacheFunnelTest.php.
 *
 * Cache::store('array') is one Repository over an ArrayStore for the test
 * case, as the application's store would be.
 */
final class ArrayCacheFunnelTest extends CacheFunnelTestCase {
    private ?Repository $repository = null;

    <<__Override>>
    protected function cache(): Repository {
        $this->repository ??= new Repository(new ArrayStore());
        return $this->repository;
    }
}

<<__EntryPoint>>
async function laravel_integration_cache_array_cache_funnel_test(
): Awaitable<void> {
    await (new ArrayCacheFunnelTest())->run();
}
