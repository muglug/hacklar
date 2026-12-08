namespace Hacklar\Test\Laravel\Image\Drivers;

use namespace HH\Lib\{C, Math, Regex, Str};
use type HackCompat\Image\ImageBytes;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Image\Transformation;
use type Illuminate\Http\Testing\FileFactory;
use type Illuminate\Image\Drivers\ImagickDriver;
use type Illuminate\Config\Repository;
use type Illuminate\Container\Container;
use type Illuminate\Image\{Image, ImageException, ImageManager, ImagePipeline};
use type Illuminate\Image\Transformations\{
    Blur,
    Contain,
    Cover,
    Crop,
    FlipHorizontally,
    FlipVertically,
    Grayscale,
    Orient,
    Resize,
    Rotate,
    Scale,
    Sharpen,
};

/**
 * Port of laravel/framework tests/Image/Drivers/ImagickDriverTest.php.
 *
 * Hack differences:
 * - getimagesizefromstring() has no Hack declaration, so sizes are read
 *   with HackCompat\Image\ImageBytes::size().
 * - Where upstream skips a format the Imagick build cannot encode, the
 *   port asserts the driver's ImageException instead and ends the case.
 *   The pinned image's ImageMagick 6.9 has no WebP or JPEG XL delegate
 *   and its AVIF/HEIC delegates encode nothing, so the webp, avif, heic
 *   and jxl cases (and the cover-and-webp case) take that path, and the
 *   webp format-conversion case checks dimensions through PNG output.
 * - The public-API HEIC case binds the config Repository and the
 *   ImageManager by class in the container.
 */
final class ImagickDriverTest extends TestCase {

    public function test_processes_cover(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(200, 200);

        $result =
            $driver->process($contents, $this->pipeline(new Cover(100, 50)));

        self::assertSame(tuple(100, 50), $this->dimensionsOf($result));
    }

    public function test_processes_optimize_to_webp(): void {
        if (!$this->canEncode('webp')) {
            return;
        }

        $driver = new ImagickDriver();

        $result = $driver->process(
            $this->fakeImageContents(),
            $this->pipeline(null, 'webp'),
        );

        self::assertSame(\IMAGETYPE_WEBP, $this->typeOf($result));
    }

    public function test_processes_optimize_to_jpeg(): void {
        $driver = new ImagickDriver();

        $result = $driver->process(
            $this->fakeImageContents(),
            $this->pipeline(null, 'jpg'),
        );

        self::assertSame(\IMAGETYPE_JPEG, $this->typeOf($result));
    }

    public function test_processes_optimize_to_png(): void {
        $driver = new ImagickDriver();

        $result = $driver->process(
            $this->fakeImageContents(),
            $this->pipeline(null, 'png'),
        );

        self::assertSame(\IMAGETYPE_PNG, $this->typeOf($result));
    }

    public function test_processes_optimize_to_gif(): void {
        $driver = new ImagickDriver();

        $result = $driver->process(
            $this->fakeImageContents(),
            $this->pipeline(null, 'gif'),
        );

        self::assertSame(\IMAGETYPE_GIF, $this->typeOf($result));
    }

    public function test_processes_optimize_to_avif(): void {
        if (!$this->canEncode('avif')) {
            return;
        }

        $driver = new ImagickDriver();

        $result = $driver->process(
            $this->fakeImageContents(),
            $this->pipeline(null, 'avif'),
        );

        // PHP's getimagesizefromstring()/finfo AVIF detection varies by the
        // libavif/libmagic versions installed, so we assert on the ISOBMFF
        // "ftyp" box and brand directly instead of relying on either.
        self::assertStringContainsString('ftyp', Str\slice($result, 0, 16));
        self::assertTrue(
            Regex\matches(Str\slice($result, 0, 32), re"/avif|avis|mif1/"),
        );
    }

    public function test_processes_avif_input(): void {
        if (!$this->canEncode('avif')) {
            return;
        }

        $driver = new ImagickDriver();
        $contents = $driver->process(
            $this->fakeImageContents(),
            $this->pipeline(null, 'avif'),
        );

        $result = $driver->process(
            $contents,
            $this->pipeline(new Cover(50, 25), 'jpg'),
        );

        self::assertSame(tuple(50, 25), $this->dimensionsOf($result));
    }

    public function test_processes_optimize_to_heic(): void {
        if (!$this->canEncode('heic')) {
            return;
        }

        $driver = new ImagickDriver();

        $result = $driver->process(
            $this->fakeImageContents(),
            $this->pipeline(null, 'heic'),
        );

        self::assertStringContainsString('ftyp', Str\slice($result, 0, 16));
        self::assertTrue(Regex\matches(
            Str\slice($result, 0, 32),
            re"/heic|heix|hevc|hevx|mif1/",
        ));
    }

    public function test_processes_heic_input(): void {
        if (!$this->canEncode('heic')) {
            return;
        }

        $driver = new ImagickDriver();
        $contents = $driver->process(
            $this->fakeImageContents(),
            $this->pipeline(null, 'heic'),
        );

        $result =
            $driver->process($contents, $this->pipeline(new Cover(50, 25)));

        self::assertStringContainsString('ftyp', Str\slice($result, 0, 16));
        self::assertTrue(Regex\matches(
            Str\slice($result, 0, 32),
            re"/heic|heix|hevc|hevx|mif1/",
        ));

        $result = $driver->process($result, $this->pipeline(null, 'jpg'));

        self::assertSame(tuple(50, 25), $this->dimensionsOf($result));
    }

    public function test_processes_optimize_to_jxl(): void {
        if (!$this->canEncode('jxl')) {
            return;
        }

        $driver = new ImagickDriver();

        $result = $driver->process(
            $this->fakeImageContents(),
            $this->pipeline(null, 'jxl'),
        );

        self::assertTrue(
            Str\starts_with($result, "\xff\x0a") ||
                Str\contains(Str\slice($result, 0, 16), 'JXL '),
        );
    }

    public function test_processes_jxl_input(): void {
        if (!$this->canEncode('jxl')) {
            return;
        }

        $driver = new ImagickDriver();
        $contents = $driver->process(
            $this->fakeImageContents(),
            $this->pipeline(null, 'jxl'),
        );

        $result =
            $driver->process($contents, $this->pipeline(new Cover(50, 25)));

        self::assertTrue(
            Str\starts_with($result, "\xff\x0a") ||
                Str\contains(Str\slice($result, 0, 16), 'JXL '),
        );

        $result = $driver->process($result, $this->pipeline(null, 'jpg'));

        self::assertSame(tuple(50, 25), $this->dimensionsOf($result));
    }

    public function test_dimensions_returns_the_display_size_for_heic(): void {
        if (!$this->canEncode('heic')) {
            return;
        }

        $driver = new ImagickDriver();

        // 137x73 is a size where HEIC's coded/padded frame differs from the display size, which
        // getimagesize() misreports; the driver must return the true display size.
        $contents = $driver->process(
            $this->fakeImageContents(400, 300),
            $this->pipeline(new Cover(137, 73), 'heic'),
        );

        self::assertSame(tuple(137, 73), $driver->dimensions($contents));
    }

    public function test_image_dimensions_are_correct_for_real_heic_through_public_api(
    ): void {
        if (!$this->canEncode('heic')) {
            return;
        }

        $heic = (new ImagickDriver())->process(
            $this->fakeImageContents(400, 300),
            $this->pipeline(new Cover(137, 73), 'heic'),
        );

        $container = new Container();
        $container->instance<Repository>(
            new Repository(dict['images' => dict['default' => 'imagick']]),
        );
        $container->instance<ImageManager>(new ImageManager($container));
        Container::setInstance($container);

        try {
            self::assertSame(tuple(137, 73), (new Image($heic))->dimensions());
        } finally {
            Container::setInstance(null);
        }
    }

    public function test_processes_optimize_to_bmp(): void {
        $driver = new ImagickDriver();

        $result = $driver->process(
            $this->fakeImageContents(),
            $this->pipeline(null, 'bmp'),
        );

        self::assertSame(\IMAGETYPE_BMP, $this->typeOf($result));
    }

    public function test_processes_cover_and_optimize_together(): void {
        if (!$this->canEncode('webp')) {
            return;
        }

        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(300, 300);

        $result = $driver->process(
            $contents,
            $this->pipeline(new Cover(75, 75), 'webp'),
        );

        self::assertSame(tuple(75, 75), $this->dimensionsOf($result));
        self::assertSame(\IMAGETYPE_WEBP, $this->typeOf($result));
    }

    public function test_processes_contain(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(400, 200);

        $result = $driver->process(
            $contents,
            $this->pipeline(new Contain(200, 200, '#ffffff')),
        );

        self::assertSame(tuple(200, 200), $this->dimensionsOf($result));
    }

    public function test_processes_contain_with_dominant_background(): void {
        $driver = new ImagickDriver();
        $contents = $this->solidColorImageContents(255, 0, 0, 400, 200);

        $result = $driver->process(
            $contents,
            $this->pipeline(new Contain(200, 200, 'dominant')),
        );

        self::assertSame(tuple(200, 200), $this->dimensionsOf($result));
    }

    public function test_dominant_color_returns_hex_for_solid_image(): void {
        $driver = new ImagickDriver();
        $contents = $this->solidColorImageContents(0, 128, 255);

        self::assertSame('#0080ff', $driver->dominantColor($contents));
    }

    public function test_dominant_color_ignores_alpha_channel(): void {
        $driver = new ImagickDriver();
        $contents = $this->semiTransparentColorImageContents(0, 128, 255, 128);

        self::assertSame('#0080ff', $driver->dominantColor($contents));
    }

    public function test_processes_crop(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(400, 200);

        $result = $driver->process(
            $contents,
            $this->pipeline(new Crop(100, 50, 10, 20)),
        );

        self::assertSame(tuple(100, 50), $this->dimensionsOf($result));
    }

    public function test_processes_resize(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(400, 200);

        $result =
            $driver->process($contents, $this->pipeline(new Resize(200, 200)));

        self::assertSame(tuple(200, 200), $this->dimensionsOf($result));
    }

    public function test_processes_rotate(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(100, 50);

        $result =
            $driver->process($contents, $this->pipeline(new Rotate(90.0)));

        self::assertSame(tuple(50, 100), $this->dimensionsOf($result));
    }

    public function test_processes_rotate_with_dominant_background(): void {
        $driver = new ImagickDriver();
        $contents = $this->solidColorImageContents(0, 255, 0, 100, 50);

        $result = $driver->process(
            $contents,
            $this->pipeline(new Rotate(45.0, 'dominant')),
        );

        self::assertNotEmpty($result);
        self::assertNotNull(ImageBytes::size($result));
    }

    public function test_processes_scale(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(400, 200);

        $result =
            $driver->process($contents, $this->pipeline(new Scale(200, 200)));

        self::assertSame(tuple(200, 100), $this->dimensionsOf($result));
    }

    public function test_processes_scale_width_only(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(400, 200);

        $result =
            $driver->process($contents, $this->pipeline(new Scale(200, null)));

        self::assertSame(tuple(200, 100), $this->dimensionsOf($result));
    }

    public function test_processes_scale_height_only(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(400, 200);

        $result =
            $driver->process($contents, $this->pipeline(new Scale(null, 100)));

        self::assertSame(tuple(200, 100), $this->dimensionsOf($result));
    }

    public function test_scale_does_not_upscale(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(100, 80);

        $result =
            $driver->process($contents, $this->pipeline(new Scale(800, 600)));

        self::assertSame(tuple(100, 80), $this->dimensionsOf($result));
    }

    public function test_format_conversion_preserves_dimensions(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(300, 200);

        $format = $this->canEncode('webp') ? 'webp' : 'png';

        $result = $driver->process($contents, $this->pipeline(null, $format));

        self::assertSame(tuple(300, 200), $this->dimensionsOf($result));
    }

    public function test_quality_preserves_dimensions(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(300, 200);

        $result = $driver->process($contents, $this->pipeline(null, null, 50));

        self::assertSame(tuple(300, 200), $this->dimensionsOf($result));
    }

    public function test_processes_orient(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(100, 100);

        $result = $driver->process($contents, $this->pipeline(new Orient()));

        self::assertSame(tuple(100, 100), $this->dimensionsOf($result));
    }

    public function test_processes_blur(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(100, 100);

        $result = $driver->process($contents, $this->pipeline(new Blur(10)));

        self::assertNotEmpty($result);
        self::assertNotSame($contents, $result);
    }

    public function test_processes_grayscale(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(100, 100);

        $result = $driver->process($contents, $this->pipeline(new Grayscale()));

        self::assertNotEmpty($result);
        self::assertNotSame($contents, $result);
    }

    public function test_processes_sharpen(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(100, 100);

        $result = $driver->process($contents, $this->pipeline(new Sharpen(10)));

        self::assertNotEmpty($result);
        self::assertNotSame($contents, $result);
    }

    public function test_processes_flip_vertically(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(100, 100);

        $result =
            $driver->process($contents, $this->pipeline(new FlipVertically()));

        self::assertNotEmpty($result);
    }

    public function test_processes_flip_horizontally(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(100, 100);

        $result = $driver->process(
            $contents,
            $this->pipeline(new FlipHorizontally()),
        );

        self::assertNotEmpty($result);
    }

    public function test_returns_image_without_options(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(100, 100);

        $result = $driver->process($contents, new ImagePipeline());

        self::assertSame(tuple(100, 100), $this->dimensionsOf($result));
    }

    public function test_quality_affects_file_size(): void {
        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents(100, 100);

        $lowResult =
            $driver->process($contents, $this->pipeline(null, 'jpg', 1));
        $highResult =
            $driver->process($contents, $this->pipeline(null, 'jpg', 100));

        self::assertLessThan(Str\length($highResult), Str\length($lowResult));
    }

    public function test_ensure_requirements_passes(): void {
        $driver = new ImagickDriver();

        $driver->ensureRequirementsAreMet();

        self::assertTrue(true);
    }

    public function test_dimensions_returns_the_decoded_size(): void {
        $driver = new ImagickDriver();
        $contents = $driver->process(
            $this->fakeImageContents(320, 240),
            $this->pipeline(new Cover(200, 150), 'png'),
        );

        self::assertSame(tuple(200, 150), $driver->dimensions($contents));
    }

    // Whether this Imagick build encodes the format, as upstream's
    // ensureImageFormatCanBeEncoded() checks; when it does not, the driver's
    // ImageException is asserted and the case ends there.
    private function canEncode(string $format): bool {
        $encodable =
            !C\is_empty(\Imagick::queryFormats(Str\uppercase($format)));
        if ($encodable) {
            try {
                $imagick = new \Imagick();
                $imagick->newImage(1, 1, new \ImagickPixel('white'));
                $imagick->setImageFormat($format);
                $encodable = $imagick->getImageBlob() !== '';
            } catch (\ImagickException $_) {
                // Some builds ship the decode delegate but no encoder.
                $encodable = false;
            }
        }

        if ($encodable) {
            return true;
        }

        $driver = new ImagickDriver();
        $contents = $this->fakeImageContents();
        self::assertThrows(
            ImageException::class,
            () ==> $driver->process($contents, $this->pipeline(null, $format)),
            'The Imagick driver cannot encode ['.$format.'] images.',
        );

        return false;
    }

    private function dimensionsOf(string $contents): (int, int) {
        $size = ImageBytes::size($contents);
        if ($size is null) {
            self::fail('The result is not a readable image.');
        }

        return tuple($size[0], $size[1]);
    }

    private function typeOf(string $contents): int {
        $size = ImageBytes::size($contents);
        if ($size is null) {
            self::fail('The result is not a readable image.');
        }

        return $size[2];
    }

    private function fakeImageContents(
        int $width = 100,
        int $height = 100,
    ): string {
        $file = (new FileFactory())->image('test.jpg', $width, $height);

        return \file_get_contents($file->path()) as string;
    }

    private function solidColorImageContents(
        int $red,
        int $green,
        int $blue,
        int $width = 100,
        int $height = 100,
    ): string {
        $imagick = new \Imagick();
        $imagick->newImage(
            $width,
            $height,
            new \ImagickPixel(Str\format('rgb(%d,%d,%d)', $red, $green, $blue)),
        );
        $imagick->setImageAlphaChannel(\Imagick::ALPHACHANNEL_OPAQUE);
        $imagick->setImageFormat('png');

        $contents = $imagick->getImageBlob();
        $imagick->clear();
        $imagick->destroy();

        return $contents;
    }

    private function semiTransparentColorImageContents(
        int $red,
        int $green,
        int $blue,
        int $alpha,
    ): string {
        $imagick = new \Imagick();
        $imagick->newImage(
            100,
            100,
            new \ImagickPixel(Str\format(
                'rgba(%d,%d,%d,%.2f)',
                $red,
                $green,
                $blue,
                $alpha / 255.0,
            )),
        );
        $imagick->setImageFormat('png');

        $contents = $imagick->getImageBlob();
        $imagick->clear();
        $imagick->destroy();

        return $contents;
    }

    private function pipeline(
        ?Transformation $transformation = null,
        ?string $format = null,
        ?int $quality = null,
    ): ImagePipeline {
        $pipeline = new ImagePipeline();

        if ($transformation is nonnull) {
            $pipeline->add($transformation);
        }

        $pipeline->output->format = $format;
        $pipeline->output->quality = $quality;

        return $pipeline;
    }
}

<<__EntryPoint>>
async function laravel_image_drivers_imagick_driver_test(): Awaitable<void> {
    await (new ImagickDriverTest())->run();
}
