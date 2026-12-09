namespace Hacklar\Test\Laravel\Integration\Support;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Config\Repository;
use type Illuminate\Filesystem\FilesystemServiceProvider;
use type Illuminate\Foundation\Application;
use type Illuminate\Support\Facades\{Config, Storage};

enum StorageFacadeTestDisk: string as string {
    Test = 'test';
    Public = 'public';
}

/**
 * Port of laravel/framework tests/Integration/Support/StorageFacadeTest.php.
 *
 * Flysystem's UnableToReadFile is Hacklar\StoragePathError, and disk reads
 * are awaited. The enum disks are a string-backed Hack enum, whose values
 * are the disk names. The bare test application gets Testbench's
 * filesystem config (a local default disk) and FilesystemServiceProvider.
 */
final class StorageFacadeTest extends ApplicationTestCase {
    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = await parent::createApplication();
        $storage = $app->storagePath();
        $app->instance<Repository>(new Repository(dict[
            'filesystems' => dict[
                'default' => 'local',
                'disks' => dict[
                    'local' =>
                        dict['driver' => 'local', 'root' => $storage.'/app'],
                ],
            ],
        ]));
        $app->register(FilesystemServiceProvider::class);
        return $app;
    }

    public async function testFakeWhenDiskNotConfiguredDoesNotThrowExceptionOnError(
    ): Awaitable<void> {
        $result = await Storage::fake('test')->get('nonExistentFile');

        self::assertNull($result);
    }

    public async function testFakeWhenThrowSetToDiskThrowsExceptionOnError(
    ): Awaitable<void> {
        Config::set('filesystems.disks.test', dict['throw' => true]);

        await self::assertThrowsAsync(
            \Hacklar\StoragePathError::class,
            () ==> Storage::fake('test')->get('nonExistentFile'),
        );
    }

    public async function testFakeWhenThrowOverwrittenUsesOverwrite(
    ): Awaitable<void> {
        Config::set('filesystems.disks.test', dict['throw' => true]);

        $result = await Storage::fake('test', dict['throw' => false])
            ->get('nonExistentFile');
        self::assertNull($result);
    }

    public async function testPersistentFakeWhenDiskNotConfiguredDoesNotThrowExceptionOnError(
    ): Awaitable<void> {
        $result = await Storage::persistentFake('test')->get('nonExistentFile');

        self::assertNull($result);
    }

    public async function testPersistentFakeWhenThrowSetToDiskThrowsExceptionOnError(
    ): Awaitable<void> {
        Config::set('filesystems.disks.test', dict['throw' => true]);

        await self::assertThrowsAsync(
            \Hacklar\StoragePathError::class,
            () ==> Storage::persistentFake('test')->get('nonExistentFile'),
        );
    }

    public async function testPersistentFakeWhenThrowOverwrittenUsesOverwrite(
    ): Awaitable<void> {
        Config::set('filesystems.disks.test', dict['throw' => true]);

        $result = await Storage::persistentFake('test', dict['throw' => false])
            ->get('nonExistentFile');
        self::assertNull($result);
    }

    public async function testStorageFakeMethodsWithEnums(): Awaitable<void> {
        self::assertNull(
            await Storage::persistentFake(StorageFacadeTestDisk::Test)
                ->get('nonExistentFile'),
        );
        self::assertNull(
            await Storage::fake(StorageFacadeTestDisk::Public)
                ->get('nonExistentFile'),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_support_storage_facade_test(
): Awaitable<void> {
    await (new StorageFacadeTest())->run();
}
