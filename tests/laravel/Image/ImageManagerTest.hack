namespace Hacklar\Test\Laravel\Image;

use type HH\Lib\Ref;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Config\Repository;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Image\{
    Driver,
    Transformation,
    TransformationHandler,
};
use type Illuminate\Filesystem\{
    Filesystem,
    FilesystemManager,
    LocalFilesystemAdapter,
};
use type Illuminate\Http\Client\Factory as HttpFactory;
use type Illuminate\Http\Client\RequestException;
use type Illuminate\Http\Testing\FileFactory;
use type Illuminate\Image\{Image, ImageException, ImageManager, ImagePipeline};

/**
 * Port of laravel/framework tests/Image/ImageManagerTest.php.
 *
 * Hack differences:
 * - The application is a Container with the config Repository, Filesystem,
 *   FilesystemManager and HTTP client Factory bound by class.
 * - Storage disks are async \Illuminate\Contracts\Filesystem\Filesystem instances, so the storage
 *   cases read through a FilesystemManager with a local disk in a temporary
 *   directory where upstream mocks the filesystem factory and disk; the
 *   lazy cases record whether the disk factory ran.
 * - A string-backed Hack enum value is its string, so the backed enum disk
 *   case passes ImageDiskStub::Public straight through.
 * - The anonymous drivers and transformations are named classes, and the
 *   recording driver keeps typed handlers.
 * - dimensions() returns a tuple.
 *
 * Left out:
 * - test_lazy_images_are_freed_without_waiting_for_the_garbage_collector:
 *   HHVM has no WeakReference or gc_disable().
 * - The Double expectations of test_from_path_is_lazy: the case still
 *   checks that fromPath() reads nothing until the bytes are needed.
 */
final class ImageManagerTest extends TestCase {

    <<__Override>>
    protected function tearDown(): void {
        Container::setInstance(null);
    }

    public function test_default_driver_returns_configured_value(): void {
        $app = $this->makeApp(dict['images.default' => 'imagick']);

        $manager = new ImageManager($app);

        self::assertSame('imagick', $manager->getDefaultDriver());
    }

    public function test_default_driver_falls_back_to_gd(): void {
        $app = $this->makeApp(dict[]);

        $manager = new ImageManager($app);

        self::assertSame('gd', $manager->getDefaultDriver());
    }

    public function test_extend_registers_custom_driver(): void {
        $app = $this->makeApp(dict['images.default' => 'custom']);

        $mockDriver = new ImageManagerTestDriverStub();

        $manager = new ImageManager($app);
        $manager->extend(
            'custom',
            (\Illuminate\Contracts\Container\Container $_app) ==> $mockDriver,
        );

        self::assertSame($mockDriver, $manager->driver('custom'));
    }

    public function test_driver_caches_resolved_instances(): void {
        $app = $this->makeApp(dict[]);

        $mockDriver = new ImageManagerTestDriverStub();

        $manager = new ImageManager($app);
        $manager->extend(
            'custom',
            (\Illuminate\Contracts\Container\Container $_app) ==> $mockDriver,
        );

        $first = $manager->driver('custom');
        $second = $manager->driver('custom');

        self::assertSame($first, $second);
    }

    public function test_throws_for_unsupported_driver(): void {
        $app = $this->makeApp(dict[]);

        $manager = new ImageManager($app);

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $manager->driver('nonexistent'),
            'Image driver [nonexistent] is not supported.',
        );
    }

    public function test_from_bytes_returns_image_with_contents(): void {
        $app = $this->makeApp(dict[]);
        $manager = new ImageManager($app);

        $contents = $this->fakeImageContents();
        $image = $manager->fromBytes($contents);

        self::assertInstanceOf(Image::class, $image);
        self::assertSame($contents, $image->toBytes());
    }

    public function test_from_path_returns_image_from_file_path(): void {
        $file = (new FileFactory())->image('test.jpg', 100, 100);
        $path = $file->path();

        $app = $this->makeApp(dict[]);
        $app->instance<Filesystem>(new Filesystem());

        $manager = new ImageManager($app);
        $image = $manager->fromPath($path);

        self::assertInstanceOf(Image::class, $image);
        self::assertNotEmpty($image->toBytes());
    }

    public function test_from_path_is_lazy(): void {
        $app = $this->makeApp(dict[]);

        $manager = new ImageManager($app);
        $image = $manager->fromPath('/some/path.jpg');

        self::assertInstanceOf(Image::class, $image);
    }

    public function test_from_storage_returns_image_from_storage_disk_path(
    ): void {
        $contents = $this->fakeImageContents();

        $app = $this->makeApp(dict[]);
        $app->instance<FilesystemManager>(
            $this->storage('public', 'images/avatar.jpg', $contents),
        );

        $manager = new ImageManager($app);
        $image = $manager->fromStorage('images/avatar.jpg', 'public');

        self::assertInstanceOf(Image::class, $image);
        self::assertSame($contents, $image->toBytes());
    }

    public function test_from_storage_accepts_backed_enum_disk(): void {
        $contents = $this->fakeImageContents();

        $app = $this->makeApp(dict[]);
        $app->instance<FilesystemManager>(
            $this->storage('public', 'images/avatar.jpg', $contents),
        );

        $manager = new ImageManager($app);
        $image =
            $manager->fromStorage('images/avatar.jpg', ImageDiskStub::Public);

        self::assertInstanceOf(Image::class, $image);
        self::assertSame($contents, $image->toBytes());
    }

    public function test_from_storage_is_lazy(): void {
        $opened = new Ref(false);
        $filesystem = new FilesystemManager('public', 'http://localhost');
        $filesystem->add(
            'public',
            (FilesystemManager $_manager) ==> {
                $opened->value = true;

                return
                    new LocalFilesystemAdapter(\sys_get_temp_dir() as string);
            },
        );

        $app = $this->makeApp(dict[]);
        $app->instance<FilesystemManager>($filesystem);

        $manager = new ImageManager($app);
        $image = $manager->fromStorage('images/avatar.jpg', 'public');

        self::assertInstanceOf(Image::class, $image);
        self::assertFalse($opened->value);
    }

    public function test_from_stream_returns_image(): void {
        $contents = $this->fakeImageContents();
        $stream = $this->memoryStream($contents);

        $app = $this->makeApp(dict[]);
        $manager = new ImageManager($app);
        $image = $manager->fromStream($stream);

        self::assertInstanceOf(Image::class, $image);
        self::assertSame($contents, $image->toBytes());

        \fclose($stream);
    }

    public function test_from_stream_is_lazy(): void {
        $contents = $this->fakeImageContents();
        $stream = $this->memoryStream($contents);

        $app = $this->makeApp(dict[]);
        $manager = new ImageManager($app);
        $image = $manager->fromStream($stream);

        self::assertInstanceOf(Image::class, $image);
        self::assertSame(0, \ftell($stream));

        \fclose($stream);
    }

    public function test_from_stream_contents_are_only_read_once(): void {
        $contents = $this->fakeImageContents();
        $stream = $this->memoryStream($contents);

        $app = $this->makeApp(dict[]);
        $manager = new ImageManager($app);
        $image = $manager->fromStream($stream);

        self::assertSame($contents, $image->toBytes());
        self::assertSame($contents, $image->toBytes());
        self::assertSame(tuple(100, 100), $image->dimensions());

        \fclose($stream);
    }

    public function test_from_stream_contents_are_shared_between_clones(
    ): void {
        $contents = $this->fakeImageContents();
        $stream = $this->memoryStream($contents);

        $app = $this->makeApp(dict[]);
        $manager = new ImageManager($app);
        $image = $manager->fromStream($stream);

        $first = $image->usingGd();
        $second = $image->usingImagick();

        self::assertSame($contents, $first->toBytes());
        self::assertSame($contents, $second->toBytes());

        \fclose($stream);
    }

    public function test_lazy_contents_are_not_shared_between_different_images(
    ): void {
        $app = $this->makeApp(dict[]);
        $manager = new ImageManager($app);

        $first = $manager->fromBase64(\base64_encode('first'));
        $second = $manager->fromBase64(\base64_encode('second'));

        self::assertSame('first', $first->toBytes());
        self::assertSame('second', $second->toBytes());
        self::assertSame('first', $first->toBytes());
    }

    public function test_from_url_is_only_fetched_once(): void {
        $contents = $this->fakeImageContents();

        $http = new HttpFactory();
        $http->fake(dict[
            'https://example.com/photo.jpg' => HttpFactory::response(
                $contents,
                200,
                dict['Content-Type' => 'image/jpeg'],
            ),
        ]);

        $app = $this->makeApp(dict[]);
        $app->instance<HttpFactory>($http);

        $manager = new ImageManager($app);
        $image = $manager->fromUrl('https://example.com/photo.jpg');

        self::assertSame($contents, $image->toBytes());
        self::assertSame($contents, $image->toBytes());
        self::assertSame(tuple(100, 100), $image->dimensions());

        $http->assertSentCount(1);
    }

    public function test_from_stream_throws_for_invalid_data(): void {
        $stream = \fopen('php://memory', 'r+') as resource;

        $app = $this->makeApp(dict[]);
        $manager = new ImageManager($app);

        self::assertThrows(
            ImageException::class,
            () ==> $manager->fromStream($stream)->toBytes(),
            'Invalid stream image data.',
        );

        \fclose($stream);
    }

    public function test_from_upload_returns_image_from_uploaded_file(): void {
        $file = (new FileFactory())->image('avatar.jpg', 100, 100);

        $app = $this->makeApp(dict[]);
        $manager = new ImageManager($app);
        $image = $manager->fromUpload($file);

        self::assertInstanceOf(Image::class, $image);
        self::assertStringEqualsFile($file->path(), $image->toBytes());
        self::assertSame($file, $image->file());
    }

    public function test_from_url_returns_image(): void {
        $contents = $this->fakeImageContents();

        $http = new HttpFactory();
        $http->fake(dict[
            'https://example.com/photo.jpg' => HttpFactory::response(
                $contents,
                200,
                dict['Content-Type' => 'image/jpeg'],
            ),
        ]);

        $app = $this->makeApp(dict[]);
        $app->instance<HttpFactory>($http);

        $manager = new ImageManager($app);
        $image = $manager->fromUrl('https://example.com/photo.jpg');

        self::assertInstanceOf(Image::class, $image);
        self::assertSame($contents, $image->toBytes());
    }

    public function test_from_url_throws_for_unsuccessful_response(): void {
        $http = new HttpFactory();
        $http->fake(dict[
            'https://example.com/missing.jpg' =>
                HttpFactory::response('not found', 404),
        ]);

        $app = $this->makeApp(dict[]);
        $app->instance<HttpFactory>($http);

        $manager = new ImageManager($app);
        $image = $manager->fromUrl('https://example.com/missing.jpg');

        self::assertInstanceOf(Image::class, $image);

        self::assertThrows(RequestException::class, () ==> $image->toBytes());
    }

    public function test_from_url_is_lazy(): void {
        $http = new HttpFactory();
        $http->fake();

        $app = $this->makeApp(dict[]);
        $app->instance<HttpFactory>($http);

        $manager = new ImageManager($app);
        $image = $manager->fromUrl('https://example.com/photo.jpg');

        self::assertInstanceOf(Image::class, $image);

        $http->assertNothingSent();
    }

    public function test_from_base64_returns_image(): void {
        $contents = $this->fakeImageContents();
        $base64 = \base64_encode($contents);

        $app = $this->makeApp(dict[]);
        $manager = new ImageManager($app);

        $image = $manager->fromBase64($base64);

        self::assertInstanceOf(Image::class, $image);
        self::assertSame($contents, $image->toBytes());
    }

    public function test_from_base64_throws_for_invalid_data(): void {
        $app = $this->makeApp(dict[]);
        $manager = new ImageManager($app);

        self::assertThrows(
            ImageException::class,
            () ==> $manager->fromBase64('!!!not-base64!!!')->toBytes(),
            'Invalid base64 image data.',
        );
    }

    public function test_extend_overwrites_previous_registration(): void {
        $app = $this->makeApp(dict[]);

        $firstDriver = new ImageManagerTestDriverStub();
        $secondDriver = new ImageManagerTestDriverStub();

        $manager = new ImageManager($app);
        $manager->extend(
            'custom',
            (\Illuminate\Contracts\Container\Container $_app) ==> $firstDriver,
        );
        $manager->extend(
            'custom',
            (\Illuminate\Contracts\Container\Container $_app) ==> $secondDriver,
        );

        self::assertSame($secondDriver, $manager->driver('custom'));
    }

    public function test_driver_caches_separately_by_name(): void {
        $app = $this->makeApp(dict[]);

        $driver1 = new ImageManagerTestDriverStub();
        $driver2 = new ImageManagerTestDriverStub();

        $manager = new ImageManager($app);
        $manager->extend(
            'one',
            (\Illuminate\Contracts\Container\Container $_app) ==> $driver1,
        );
        $manager->extend(
            'two',
            (\Illuminate\Contracts\Container\Container $_app) ==> $driver2,
        );

        self::assertSame($driver1, $manager->driver('one'));
        self::assertSame($driver2, $manager->driver('two'));
        self::assertNotSame($manager->driver('one'), $manager->driver('two'));
    }

    public function test_transform_using_applies_handlers_to_new_driver_instances(
    ): void {
        $app = $this->makeApp(dict[]);
        $driver = new ImageManagerTestRecordingDriver();
        $callback = (
            \HackCompat\Image\EditableImage $image,
            Transformation $_,
        ) ==> $image;

        $manager = new ImageManager($app);
        $manager->extend(
            'custom',
            (\Illuminate\Contracts\Container\Container $_app) ==> $driver,
        );
        $manager->transformUsing(
            'custom',
            ImageManagerTestTransformation::class,
            $callback,
        );

        $resolved = $manager->driver('custom')
            as ImageManagerTestRecordingDriver;

        self::assertSame(
            $callback,
            $resolved->handlers[nameof ImageManagerTestTransformation] ?? null,
        );
    }

    public function test_transform_using_applies_handlers_to_resolved_driver_instances(
    ): void {
        $app = $this->makeApp(dict[]);
        $driver = new ImageManagerTestRecordingDriver();
        $callback = (
            \HackCompat\Image\EditableImage $image,
            Transformation $_,
        ) ==> $image;

        $manager = new ImageManager($app);
        $manager->extend(
            'custom',
            (\Illuminate\Contracts\Container\Container $_app) ==> $driver,
        );
        $manager->driver('custom');
        $manager->transformUsing(
            'custom',
            ImageManagerTestTransformation::class,
            $callback,
        );

        self::assertSame(
            $callback,
            $driver->handlers[nameof ImageManagerTestTransformation] ?? null,
        );
    }

    private function fakeImageContents(): string {
        $file = (new FileFactory())->image('test.jpg', 100, 100);

        return \file_get_contents($file->path()) as string;
    }

    private function memoryStream(string $contents): resource {
        $stream = \fopen('php://memory', 'r+') as resource;
        \fwrite($stream, $contents);
        \rewind($stream);

        return $stream;
    }

    // A FilesystemManager whose disk holds the file in a temporary directory.
    private function storage(
        string $disk,
        string $path,
        string $contents,
    ): FilesystemManager {
        $root = \sys_get_temp_dir().
            '/image-manager-test-'.
            \bin2hex(\random_bytes(8));
        \mkdir(\dirname($root.'/'.$path), 0777, true);
        \file_put_contents($root.'/'.$path, $contents);

        $filesystem = new FilesystemManager($disk, 'http://localhost');
        $filesystem->add(
            $disk,
            (FilesystemManager $_manager) ==> new LocalFilesystemAdapter($root),
        );

        return $filesystem;
    }

    private function makeApp(dict<arraykey, mixed> $config): Container {
        $app = new Container();

        $app->instance<Repository>(new Repository($config));

        return $app;
    }
}

enum ImageDiskStub: string as string {
    Public = 'public';
}

final class ImageManagerTestDriverStub implements Driver {
    public function process(
        string $contents,
        ImagePipeline $_pipeline,
    ): string {
        return $contents;
    }

    public function dominantColor(string $_contents): string {
        return '#000000';
    }

    public function dimensions(string $_contents): (int, int) {
        return tuple(0, 0);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function transformUsing(
        classname<Transformation> $_transformation,
        TransformationHandler $_callback,
    ): this {
        return $this;
    }
}

final class ImageManagerTestRecordingDriver implements Driver {
    public dict<classname<Transformation>, TransformationHandler> $handlers =
        dict[];

    public function process(
        string $contents,
        ImagePipeline $_pipeline,
    ): string {
        return $contents;
    }

    public function dominantColor(string $_contents): string {
        return '#000000';
    }

    public function dimensions(string $_contents): (int, int) {
        return tuple(0, 0);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function transformUsing(
        classname<Transformation> $transformation,
        TransformationHandler $callback,
    ): this {
        $this->handlers[$transformation] = $callback;

        return $this;
    }
}

final class ImageManagerTestTransformation implements Transformation {}

<<__EntryPoint>>
async function laravel_image_image_manager_test(): Awaitable<void> {
    await (new ImageManagerTest())->run();
}
