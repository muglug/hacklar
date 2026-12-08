namespace Hacklar\Test\Laravel\Integration\Cache;

use type Illuminate\Cache\{FileStore, Repository};
use type Illuminate\Filesystem\Filesystem;

/**
 * Port of laravel/framework tests/Integration/Cache/FileCacheFunnelTest.php.
 *
 * Cache::store('file') is a Repository over a FileStore in a temporary
 * directory.
 */
final class FileCacheFunnelTest extends CacheFunnelTestCase {
    private ?Repository $repository = null;

    <<__Override>>
    protected function cache(): Repository {
        $this->repository ??= new Repository(new FileStore(
            new Filesystem(),
            \sys_get_temp_dir().'/laravel-file-cache-funnel-'.\getmypid(),
        ));
        return $this->repository;
    }
}

<<__EntryPoint>>
async function laravel_integration_cache_file_cache_funnel_test(
): Awaitable<void> {
    await (new FileCacheFunnelTest())->run();
}
