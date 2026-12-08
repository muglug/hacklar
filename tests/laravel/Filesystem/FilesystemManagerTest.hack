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
 * and sftp drivers, read-only, scoped and read-through disks built from
 * config, lazy root creation, testCustomDriverStaticClosure and
 * testInvokableObjectDriverClosure (closure binding and first-class
 * callables are the same here).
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
