namespace Hacklar\Test\Laravel\Http;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Http\Testing\FileFactory;

/**
 * Port of laravel/framework tests/Http/HttpTestingFileFactoryTest.php.
 *
 * HHVM's bundled GD reports JPEG, PNG, GIF and WBMP support and has no
 * imagewebp or imagebmp, so testImageWebp and testImageBmp check that
 * those formats throw the LogicException Laravel throws when the image
 * function is missing (testImageBmp has no GD check upstream, which
 * assumes PHP 7.2+'s imagebmp). Skipped cases return early, as PHPUnit's
 * markTestSkipped would. getRealPath() is path(), the temporary file's
 * path.
 */
final class HttpTestingFileFactoryTest extends TestCase {
    public function testImagePng(): void {
        if (!self::isGDSupported('PNG Support')) return;

        $image = (new FileFactory())->image('test.png', 15, 20);

        $info = self::imageSize($image->path());

        self::assertSame('image/png', $info['mime'] ?? null);
        self::assertSame(15, $info[0] ?? null);
        self::assertSame(20, $info[1] ?? null);
    }

    public function testImageJpeg(): void {
        if (!self::isGDSupported('JPEG Support')) return;

        $jpeg = (new FileFactory())->image('test.jpeg', 15, 20);
        $jpg = (new FileFactory())->image('test.jpg');

        $info = self::imageSize($jpeg->path());

        self::assertSame('image/jpeg', $info['mime'] ?? null);
        self::assertSame(15, $info[0] ?? null);
        self::assertSame(20, $info[1] ?? null);
        self::assertSame('image/jpeg', \mime_content_type($jpg->path()));
    }

    public function testImageGif(): void {
        if (!self::isGDSupported('GIF Create Support')) return;

        $image = (new FileFactory())->image('test.gif');

        self::assertSame('image/gif', \mime_content_type($image->path()));
    }

    public function testImageWebp(): void {
        if (!self::isGDSupported('WebP Support')) {
            self::assertThrows(
                \LogicException::class,
                () ==> (new FileFactory())->image('test.webp'),
                'imagewebp function is not defined and image cannot be generated.',
            );
            return;
        }

        $image = (new FileFactory())->image('test.webp');

        self::assertSame('image/webp', \mime_content_type($image->path()));
    }

    public function testImageWbmp(): void {
        if (!self::isGDSupported('WBMP Support')) return;

        $image = (new FileFactory())->image('test.wbmp');

        self::assertSame(
            'image/vnd.wap.wbmp',
            self::imageSize($image->path())['mime'] ?? null,
        );
    }

    public function testImageBmp(): void {
        if (!self::isGDSupported('BMP Support')) {
            self::assertThrows(
                \LogicException::class,
                () ==> (new FileFactory())->image('test.bmp'),
                'imagebmp function is not defined and image cannot be generated.',
            );
            return;
        }

        $image = (new FileFactory())->image('test.bmp');

        self::assertSame('image/bmp', \mime_content_type($image->path()));
    }

    public function testCreateWithMimeType(): void {
        self::assertSame(
            'audio/webm',
            (new FileFactory())->create('someaudio.webm', 0, 'audio/webm')
                ->getMimeType(),
        );
    }

    public function testCreateWithoutMimeType(): void {
        self::assertSame(
            'video/webm',
            (new FileFactory())->create('someaudio.webm')->getMimeType(),
        );
    }

    public function testCreateWithContentReportsItsSize(): void {
        $file = (new FileFactory())->create('notes.txt', 'hello');

        self::assertSame(5, $file->getSize());
        self::assertSame('hello', $file->get());
    }

    <<DataProvider('generateImageDataProvider')>>
    public function testCallingCreateWithoutGDLoadedThrowsAnException(
        string $fileExtension,
        string $driver,
    ): void {
        if (self::isGDSupported($driver)) return;

        self::assertThrows(
            \LogicException::class,
            () ==> (new FileFactory())->image('test.'.$fileExtension),
        );
    }

    public function generateImageDataProvider(): dict<string, vec<string>> {
        return dict[
            'jpeg' => vec['jpeg', 'JPEG Support'],
            'png' => vec['png', 'PNG Support'],
            'gif' => vec['gif', 'GIF Create Support'],
            'webp' => vec['webp', 'WebP Support'],
            'wbmp' => vec['wbmp', 'WBMP Support'],
            'bmp' => vec['bmp', 'BMP Support'],
        ];
    }

    private static function isGDSupported(string $driver): bool {
        $gdInfo = dict(\gd_info() as KeyedContainer<_, _>);

        return ($gdInfo[$driver] ?? false) === true;
    }

    private static function imageSize(string $path): dict<arraykey, mixed> {
        $_extra = null;
        return
            dict(\getimagesize($path, inout $_extra) as KeyedContainer<_, _>);
    }
}

<<__EntryPoint>>
async function laravel_http_http_testing_file_factory_test(): Awaitable<void> {
    await (new HttpTestingFileFactoryTest())->run();
}
