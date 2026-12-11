namespace Hacklar\Test\Laravel\Filesystem;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Filesystem\{
    Cloud,
    Filesystem as FilesystemContract,
};
use type Illuminate\Filesystem\{
    AwsS3V3Adapter,
    FilesystemManager,
    LocalFilesystemAdapter,
    ReadThroughFilesystemAdapter,
};

/**
 * Port of laravel/framework tests/Filesystem/FilesystemManagerTest.php.
 *
 * The manager is built with its default disk and the application origin
 * rather than an Application, and disks are added by name (add()) or built
 * from a config array (build()). Disk names are strings, so the enum cases
 * pass names (testCanSetDiskUsingEnum, testCanForgetDiskUsingEnum,
 * testCanPurgeDiskUsingEnum keep their bodies), and set() takes a disk, so
 * the stdClass placeholders are local disks. Custom drivers receive the
 * manager and the config, as Laravel binds the closure to the manager.
 * The S3 adapter's url() is the object's endpoint URL and publicUrl() the
 * configured public URL. Left out: the S3 credential provider, access point and ECS cases (the
 * S3 adapter signs with static credentials or the default chain), the ftp
 * and sftp drivers, the scoped visibility and throw cases, read-only and
 * read-through disks built from config (the read-through cases build the adapter over two local disks,
 * with the Promotion setting for Laravel's copy option; the read-only
 * primary cases and the visibility case are left out, as local disks are
 * writable and visibility is per disk), lazy root creation, testCustomDriverStaticClosure and
 * testInvokableObjectDriverClosure (closure binding and first-class
 * callables are the same here).
 *
 * Left out by name:
 * - S3 credential providers, access points, R2 and ECS (static credentials
 *   or the default chain):
 *   testEcsS3DiskUsesExplicitEndpointAndIgnoresStaticCredentials,
 *   testS3DisksRouteAccessPointsAndR2ToTheirOwnEndpoints,
 *   testS3CredentialProviderOptionsAndMemoization,
 *   testS3InstanceCredentialProvider,
 *   testS3RejectsUnknownCredentialProviders,
 *   testS3PreservesExistingCredentialConfigurations.
 * - Lazy root creation, path-based MIME detection, read-only disks and
 *   scoped visibility/throw options built from config:
 *   testCanBuildLocalDisksThatLazilyCreateTheirRootDirectory,
 *   testCanBuildRemoteDisksThatDetectMimeTypesUsingThePath,
 *   testCanBuildReadOnlyDisks, testCanBuildScopedDisksWithVisibility,
 *   testCanBuildScopedDisksWithThrow.
 * - Read-through cases with an unwritable primary, per-file visibility and
 *   URL delegation (local disks are writable and visibility is per disk):
 *   testReadThroughDisksFailToMoveOrCopyWhenThePrimaryDiskIsUnwritable,
 *   testReadThroughDiskPromotionFailuresAreBestEffortByDefault,
 *   testReadThroughDiskCanThrowOnPromotionFailures,
 *   testReadThroughDisksSetVisibilityOnTheDiskContainingTheFile,
 *   testReadThroughDisksDelegateUrlsToTheDiskContainingTheFile.
 * - Flysystem adapter decorator tracking (no decorated Flysystem adapters):
 *   testKeepTrackOfAdapterDecoration.
 */
final class FilesystemManagerTest extends TestCase {
    private string $root = '';

    <<__Override>>
    protected function setUp(): void {
        $this->root = \sys_get_temp_dir().
            '/laravel-filesystem-manager-'.
            \bin2hex(\random_bytes(6));
        \mkdir($this->root, 0777, true);
    }

    <<__Override>>
    protected function tearDown(): void {
        (new \Illuminate\Filesystem\Filesystem())->deleteDirectory($this->root);
    }

    public function testExceptionThrownOnUnsupportedDriver(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> self::manager()->build(dict['driver' => 'unknown']),
            'Driver [unknown] is not supported.',
        );
    }

    public function testCanBuildOnDemandDisk(): void {
        $disk = self::manager()->build(dict[
            'driver' => 'local',
            'root' => $this->root.'/my-custom-path',
            'url' => 'my-custom-url',
            'visibility' => 'public',
        ]);
        self::assertInstanceOf(FilesystemContract::class, $disk);
    }

    public async function testCanBuildScopedDisks(): Awaitable<void> {
        $filesystem = self::manager();
        $root = $this->root.'/to-be-scoped';
        $filesystem->add(
            'local',
            $m ==> $m->build(dict['driver' => 'local', 'root' => $root]),
        );
        $local = $filesystem->disk('local');
        $scoped = $filesystem->build(dict[
            'driver' => 'scoped',
            'disk' => 'local',
            'prefix' => 'path-prefix',
        ]);

        await $scoped->put('dirname/filename.txt', 'file content');
        self::assertSame(
            'file content',
            await $local->get('path-prefix/dirname/filename.txt'),
        );
    }

    public async function testCanBuildScopedDiskFromScopedDisk(
    ): Awaitable<void> {
        $filesystem = self::manager();
        $root = $this->root.'/root-to-be-scoped';
        $filesystem->add(
            'local',
            $m ==> $m->build(dict['driver' => 'local', 'root' => $root]),
        );
        $filesystem->add(
            'scoped-from-root',
            $m ==> $m->build(dict[
                'driver' => 'scoped',
                'disk' => 'local',
                'prefix' => 'scoped-from-root-prefix',
            ]),
        );
        $nestedScoped = $filesystem->build(dict[
            'driver' => 'scoped',
            'disk' => 'scoped-from-root',
            'prefix' => 'nested-scoped-prefix',
        ]);

        await $nestedScoped->put('dirname/filename.txt', 'file content');
        self::assertSame(
            'file content',
            await $filesystem->disk('local')
                ->get(
                    'scoped-from-root-prefix/nested-scoped-prefix/dirname/filename.txt',
                ),
        );
    }

    public async function testCanBuildInlineScopedDisks(): Awaitable<void> {
        $root = $this->root.'/to-be-scoped';
        $scoped = self::manager()->build(dict[
            'driver' => 'scoped',
            'disk' => dict['driver' => 'local', 'root' => $root],
            'prefix' => 'path-prefix',
        ]);

        await $scoped->put('dirname/filename.txt', 'file content');
        self::assertTrue(\is_dir($root.'/path-prefix'));
        self::assertSame(
            'file content',
            \file_get_contents($root.'/path-prefix/dirname/filename.txt'),
        );
    }

    public function testScopedDiskRequiresADiskAndPrefix(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> self::manager()
                ->build(dict['driver' => 'scoped', 'prefix' => 'p']),
            'Scoped disk is missing "disk" configuration option.',
        );
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> self::manager()
                ->build(dict['driver' => 'scoped', 'disk' => 'local']),
            'Scoped disk is missing "prefix" configuration option.',
        );
    }

    public function testCanSetDiskUsingEnum(): void {
        $filesystem = self::manager();
        $disk = new LocalFilesystemAdapter($this->root);
        $filesystem->set('local', $disk);
        self::assertSame($disk, $filesystem->disk('local'));
    }

    public function testCanForgetDiskUsingEnum(): void {
        $filesystem = $this->filesystemManagerWithLocalDisks();
        $local = new LocalFilesystemAdapter($this->root);
        $backup = new LocalFilesystemAdapter($this->root);
        $filesystem->set('local', $local);
        $filesystem->set('backup', $backup);

        $filesystem->forgetDisk('local');

        self::assertNotSame($local, $filesystem->disk('local'));
        self::assertSame($backup, $filesystem->disk('backup'));

        $filesystem->forgetDisk(vec['backup']);

        self::assertNotSame($backup, $filesystem->disk('backup'));
    }

    public function testCanPurgeDiskUsingEnum(): void {
        $filesystem = $this->filesystemManagerWithLocalDisks();
        $local = new LocalFilesystemAdapter($this->root);
        $filesystem->set('local', $local);

        $filesystem->purge('local');

        self::assertNotSame($local, $filesystem->disk('local'));
    }

    public async function testCanBuildLocalDisksThatEagerlyCreateTheirRootDirectory(
    ): Awaitable<void> {
        $root = $this->root.'/eager-root';
        $disk =
            self::manager()->build(dict['driver' => 'local', 'root' => $root]);
        self::assertDirectoryExists($root);
        await $disk->write('filename.txt', 'file content');
        self::assertSame('file content', await $disk->read('filename.txt'));
    }

    public function testCustomDriverClosureBoundObjectIsFilesystemManager(
    ): void {
        $manager = self::manager();
        $seen = new \HH\Lib\Ref(null);
        $disk = new LocalFilesystemAdapter($this->root);
        $manager->extend('custom', ($m, $_config) ==> {
            $seen->value = $m;
            return $disk;
        });
        $manager->add('custom', $m ==> $m->build(dict['driver' => 'custom']));
        self::assertSame($disk, $manager->disk('custom'));
        self::assertSame($manager, $seen->value);
    }

    // Laravel's s3 driver: a Cloud disk with the configured URL.
    public function testCanBuildS3Disks(): void {
        $manager = self::manager();
        $disk = $manager->build(dict[
            'driver' => 's3',
            'key' => 'key',
            'secret' => 'secret',
            'region' => 'us-west-2',
            'bucket' => 'my-bucket',
            'url' => 'https://cdn.example.com',
            'visibility' => 'public',
        ]);
        self::assertInstanceOf(AwsS3V3Adapter::class, $disk);
        self::assertInstanceOf(Cloud::class, $disk);
        self::assertSame(
            'https://my-bucket.s3.us-west-2.amazonaws.com/avatars/1.png',
            ($disk as Cloud)->url('avatars/1.png'),
        );
        self::assertSame(
            'https://cdn.example.com/avatars/1.png',
            ($disk as AwsS3V3Adapter)->publicUrl('avatars/1.png'),
        );
        $manager->set('s3', $disk);
        self::assertSame($disk, $manager->cloud());
        self::assertSame('s3', $manager->getDefaultCloudDriver());
        self::assertSame('local', $manager->getDefaultDriver());
    }

    public async function testCanBuildReadThroughDisks(): Awaitable<void> {
        list($primary, $fallback, $readThrough) = $this->readThroughDisks();

        await $fallback->put('fallback.txt', 'fallback contents');
        await $fallback->put('hidden-from-listing.txt', 'contents');
        await $primary->put('primary.txt', 'primary contents');
        await $primary->put('preferred.txt', 'primary version');
        await $fallback->put('preferred.txt', 'fallback version');

        self::assertTrue(await $readThrough->exists('fallback.txt'));
        self::assertSame(
            \HH\Lib\Str\length('fallback contents'),
            await $readThrough->size('fallback.txt'),
        );
        self::assertSame(
            \HH\Lib\Str\length('fallback contents'),
            await $readThrough->fileSize('fallback.txt'),
        );
        self::assertTrue(await $primary->missing('fallback.txt'));
        self::assertSame(
            vec['preferred.txt', 'primary.txt'],
            await $readThrough->files('', false),
        );

        self::assertSame(
            'fallback contents',
            await $readThrough->get('fallback.txt'),
        );
        self::assertSame(
            'fallback contents',
            await $primary->get('fallback.txt'),
        );
        self::assertSame(
            'primary version',
            await $readThrough->get('preferred.txt'),
        );

        await $readThrough->put('written.txt', 'written contents');

        self::assertSame(
            'written contents',
            await $primary->get('written.txt'),
        );
        self::assertTrue(await $fallback->missing('written.txt'));
    }

    public async function testReadThroughDisksPromoteStreams(
    ): Awaitable<void> {
        list($primary, $fallback, $readThrough) = $this->readThroughDisks();

        await $fallback->put('stream.txt', 'stream contents');

        $stream = await $readThrough->readStream('stream.txt') as nonnull;

        self::assertSame('stream contents', await $stream->readAllAsync());
        self::assertSame('stream contents', await $primary->get('stream.txt'));

        $stream->close();
    }

    public async function testReadThroughDisksDoNotCopyWhenDisabled(
    ): Awaitable<void> {
        list($primary, $fallback, $readThrough) =
            $this->readThroughDisks(\Hacklar\Promotion::NEVER);

        await $fallback->put('fallback.txt', 'fallback contents');

        self::assertSame(
            'fallback contents',
            await $readThrough->get('fallback.txt'),
        );
        self::assertTrue(await $primary->missing('fallback.txt'));

        await $fallback->put('stream.txt', 'stream contents');

        $stream = await $readThrough->readStream('stream.txt') as nonnull;

        self::assertSame('stream contents', await $stream->readAllAsync());
        self::assertTrue(await $primary->missing('stream.txt'));

        $stream->close();
    }

    public async function testReadThroughDisksDeleteFilesFromBothDisks(
    ): Awaitable<void> {
        list($primary, $fallback, $readThrough) = $this->readThroughDisks();

        await $fallback->put('file.txt', 'contents');
        await $readThrough->get('file.txt');

        await $readThrough->delete('file.txt');
        self::assertTrue(await $primary->missing('file.txt'));
        self::assertTrue(await $fallback->missing('file.txt'));
        self::assertTrue(await $readThrough->missing('file.txt'));
    }

    public async function testReadThroughDisksDeleteDirectoriesFromBothDisks(
    ): Awaitable<void> {
        list($primary, $fallback, $readThrough) = $this->readThroughDisks();

        await $primary->put('directory/primary.txt', 'primary contents');
        await $fallback->put('directory/fallback.txt', 'fallback contents');

        await $readThrough->deleteDirectory('directory');
        self::assertTrue(await $primary->directoryMissing('directory'));
        self::assertTrue(await $fallback->directoryMissing('directory'));
        self::assertTrue(await $readThrough->directoryMissing('directory'));
    }

    public async function testReadThroughDisksDoNotResurrectMovedFiles(
    ): Awaitable<void> {
        list($primary, $fallback, $readThrough) = $this->readThroughDisks();

        await $fallback->put('source.txt', 'contents');
        await $readThrough->get('source.txt');

        self::assertTrue(
            await $readThrough->move('source.txt', 'destination.txt'),
        );
        self::assertSame('contents', await $primary->get('destination.txt'));
        self::assertTrue(await $primary->missing('source.txt'));
        self::assertTrue(await $fallback->missing('source.txt'));
        self::assertTrue(await $readThrough->missing('source.txt'));
    }

    public async function testReadThroughDisksMoveFilesThatOnlyExistOnTheFallbackDisk(
    ): Awaitable<void> {
        list($primary, $fallback, $readThrough) = $this->readThroughDisks();

        await $fallback->put('source.txt', 'contents');

        self::assertTrue(
            await $readThrough->move('source.txt', 'destination.txt'),
        );
        self::assertSame('contents', await $primary->get('destination.txt'));
        self::assertTrue(await $fallback->missing('source.txt'));
        self::assertTrue(await $readThrough->missing('source.txt'));
    }

    public async function testReadThroughDisksCopyFilesThatOnlyExistOnTheFallbackDisk(
    ): Awaitable<void> {
        list($primary, $fallback, $readThrough) = $this->readThroughDisks();

        await $fallback->put('source.txt', 'contents');

        self::assertTrue(
            await $readThrough->copy('source.txt', 'destination.txt'),
        );
        self::assertSame('contents', await $primary->get('destination.txt'));
        self::assertSame('contents', await $fallback->get('source.txt'));
        self::assertSame('contents', await $readThrough->get('source.txt'));
    }

    public async function testReadThroughDisksCopyFromTheFallbackDiskWithoutPromotingTheSourceWhenDisabled(
    ): Awaitable<void> {
        list($primary, $fallback, $readThrough) =
            $this->readThroughDisks(\Hacklar\Promotion::NEVER);

        await $fallback->put('source.txt', 'contents');

        self::assertTrue(
            await $readThrough->copy('source.txt', 'destination.txt'),
        );
        self::assertSame('contents', await $primary->get('destination.txt'));
        self::assertTrue(await $primary->missing('source.txt'));
        self::assertSame('contents', await $fallback->get('source.txt'));

        self::assertTrue(await $readThrough->move('source.txt', 'moved.txt'));
        self::assertSame('contents', await $primary->get('moved.txt'));
        self::assertTrue(await $primary->missing('source.txt'));
        self::assertTrue(await $fallback->missing('source.txt'));
    }

    public async function testReadThroughDisksFailToMoveOrCopyMissingFiles(
    ): Awaitable<void> {
        list($_, $_, $readThrough) = $this->readThroughDisks();

        self::assertFalse(
            await $readThrough->move('missing.txt', 'destination.txt'),
        );
        self::assertFalse(
            await $readThrough->copy('missing.txt', 'destination.txt'),
        );
    }

    private function readThroughDisks(
        \Hacklar\Promotion $promotion = \Hacklar\Promotion::BEST_EFFORT,
    ): (
        LocalFilesystemAdapter,
        LocalFilesystemAdapter,
        ReadThroughFilesystemAdapter,
    ) {
        \mkdir($this->root.'/primary');
        \mkdir($this->root.'/fallback');
        $primary = new LocalFilesystemAdapter($this->root.'/primary');
        $fallback = new LocalFilesystemAdapter($this->root.'/fallback');
        return tuple(
            $primary,
            $fallback,
            new ReadThroughFilesystemAdapter(
                $primary,
                $fallback,
                $promotion,
                new \Illuminate\Log\Logger(\Hacklar\LogLevel::ERROR, $_ ==> {}),
            ),
        );
    }

    private function filesystemManagerWithLocalDisks(): FilesystemManager {
        $manager = self::manager();
        foreach (vec['local', 'backup'] as $name) {
            $root = $this->root.'/'.$name;
            $manager->add(
                $name,
                $m ==> $m->build(dict['driver' => 'local', 'root' => $root]),
            );
        }
        return $manager;
    }

    private static function manager(): FilesystemManager {
        return new FilesystemManager('local', 'http://localhost');
    }
}

<<__EntryPoint>>
async function laravel_filesystem_filesystem_manager_test(): Awaitable<void> {
    await (new FilesystemManagerTest())->run();
}
