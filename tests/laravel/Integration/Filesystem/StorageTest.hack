namespace Hacklar\Test\Laravel\Integration\Filesystem;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Config\Repository;
use type Illuminate\Filesystem\{FilesystemAdapter, FilesystemServiceProvider};
use type Illuminate\Foundation\Application;
use type Illuminate\Process\Factory as ProcessFactory;
use type Illuminate\Support\Facades\Storage;

/**
 * Port of laravel/framework tests/Integration/Filesystem/StorageTest.php.
 *
 * The bare test application gets Testbench's public disk (storage/app/public)
 * and FilesystemServiceProvider; the stub is a small file rather than the
 * StardewTaylor.png fixture, and File:: calls are PHP's file functions.
 * Disk calls are awaited. testConditionable passes the delete as when()'s
 * callback, as there is no higher-order proxy. Symfony's Process is
 * Illuminate\Process, and HHVM's clearstatcache() takes no arguments.
 */
final class StorageTest extends ApplicationTestCase {
    private string $stubFile = '';

    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = await parent::createApplication();
        $storage = $app->storagePath();
        $app->instance<Repository>(new Repository(dict[
            'filesystems' => dict[
                'default' => 'local',
                'disks' => dict[
                    'local' => dict[
                        'driver' => 'local',
                        'root' => $storage.'/app',
                    ],
                    'public' => dict[
                        'driver' => 'local',
                        'root' => $storage.'/app/public',
                        'visibility' => 'public',
                    ],
                ],
            ],
        ]));
        $app->register(FilesystemServiceProvider::class);
        return $app;
    }

    <<__Override>>
    protected function setUp(): void {
        $this->afterApplicationCreated(() ==> {
            $dir = $this->app->storagePath('app/public');
            if (!\is_dir($dir)) \mkdir($dir, 0777, true);
            $this->stubFile = $dir.'/StardewTaylor.png';
            \file_put_contents($this->stubFile, 'stub image');
        });

        $this->beforeApplicationDestroyed(async () ==> {
            if (\is_file($this->stubFile)) \unlink($this->stubFile);
        });

        parent::setUp();
    }

    private static function public(): FilesystemAdapter {
        return Storage::disk('public') as FilesystemAdapter;
    }

    public async function testItCanDeleteViaStorage(): Awaitable<void> {
        await self::public()->assertExists('StardewTaylor.png');
        self::assertTrue(await self::public()->exists('StardewTaylor.png'));

        await self::public()->delete('StardewTaylor.png');

        await self::public()->assertMissing('StardewTaylor.png');
        self::assertFalse(await self::public()->exists('StardewTaylor.png'));
    }

    public async function testItCanDeleteViaFilesystemShouldUpdatesStorage(
    ): Awaitable<void> {
        await self::public()->assertExists('StardewTaylor.png');
        self::assertTrue(await self::public()->exists('StardewTaylor.png'));

        \unlink($this->stubFile);

        await self::public()->assertMissing('StardewTaylor.png');
        self::assertFalse(await self::public()->exists('StardewTaylor.png'));
    }

    public async function testItCanDeleteViaFilesystemRequiresManualClearStatCacheOnStorageFromDifferentProcess(
    ): Awaitable<void> {
        await self::public()->assertExists('StardewTaylor.png');
        self::assertTrue(await self::public()->exists('StardewTaylor.png'));

        await (new ProcessFactory())->run(vec['rm', $this->stubFile]);

        \clearstatcache();
        await self::public()->assertMissing('StardewTaylor.png');
        self::assertFalse(await self::public()->exists('StardewTaylor.png'));
    }

    public async function testConditionable(): Awaitable<void> {
        await self::public()->assertExists('StardewTaylor.png');
        self::assertTrue(await self::public()->exists('StardewTaylor.png'));

        $deleted = new \HH\Lib\Ref(vec[]);
        self::public()->when(false, ($disk, $_) ==> {
            $deleted->value[] = $disk->delete('StardewTaylor.png');
        });
        foreach ($deleted->value as $pending)
            await $pending;

        await self::public()->assertExists('StardewTaylor.png');
        self::assertTrue(await self::public()->exists('StardewTaylor.png'));

        self::public()->when(true, ($disk, $_) ==> {
            $deleted->value[] = $disk->delete('StardewTaylor.png');
        });
        foreach ($deleted->value as $pending)
            await $pending;

        await self::public()->assertMissing('StardewTaylor.png');
        self::assertFalse(await self::public()->exists('StardewTaylor.png'));
    }

    public async function testItCanDeleteDirectoryViaStorage(
    ): Awaitable<void> {
        if (!await self::public()->exists('testdir')) {
            await self::public()->makeDirectory('testdir');
        }

        await self::public()->assertExists('testdir');
        self::assertTrue(await self::public()->exists('testdir'));

        await self::public()->deleteDirectory('testdir');

        await self::public()->assertMissing('testdir');
        self::assertFalse(await self::public()->exists('testdir'));
    }
}

<<__EntryPoint>>
async function laravel_integration_filesystem_storage_test(): Awaitable<void> {
    await (new StorageTest())->run();
}
