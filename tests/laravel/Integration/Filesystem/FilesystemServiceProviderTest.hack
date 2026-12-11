namespace Hacklar\Test\Laravel\Integration\Filesystem;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Config\Repository;
use type Illuminate\Filesystem\FilesystemServiceProvider;

/**
 * Port of laravel/framework
 * tests/Integration/Filesystem/FilesystemServiceProviderTest.php.
 *
 * config() is a config repository bound in the application, and
 * storage_path() is a directory under the system temporary directory (the
 * disks are never built). expectExceptionObject() is a try/catch on the
 * exception's class and message.
 */
final class FilesystemServiceProviderTest extends ApplicationTestCase {
    private function config(dict<string, mixed> $disks): Repository {
        $config =
            new Repository(dict['filesystems' => dict['disks' => $disks]]);
        $this->app->instance<Repository>($config);
        return $config;
    }

    private static function storagePath(string $path): string {
        return \sys_get_temp_dir().'/storage/'.$path;
    }

    public function test_it_throws_when_served_disks_have_conflicting_uris(
    ): void {
        $this->config(dict[
            'local' => dict[
                'driver' => 'local',
                'root' => self::storagePath('app'),
                'serve' => true,
            ],
            'other' => dict[
                'driver' => 'local',
                'root' => self::storagePath('other'),
                'serve' => true,
            ],
        ]);

        try {
            (new FilesystemServiceProvider($this->app))->boot();
            self::fail('Expected an InvalidArgumentException.');
        } catch (\InvalidArgumentException $e) {
            self::assertSame(
                'The [other] disk conflicts with the [local] disk at [/storage]. Each served disk must have a unique URL.',
                $e->getMessage(),
            );
        }
    }

    public function test_served_disks_with_unique_urls_do_not_conflict(): void {
        $config = $this->config(dict[
            'local' => dict[
                'driver' => 'local',
                'root' => self::storagePath('app'),
                'serve' => true,
                'url' => '/storage',
            ],
            'other' => dict[
                'driver' => 'local',
                'root' => self::storagePath('other'),
                'serve' => true,
                'url' => '/other',
            ],
        ]);

        (new FilesystemServiceProvider($this->app))->boot();

        self::assertCount(2, $config->get('filesystems.disks'));
    }
}

<<__EntryPoint>>
async function laravel_integration_filesystem_filesystem_service_provider_test(
): Awaitable<void> {
    await (new FilesystemServiceProviderTest())->run();
}
