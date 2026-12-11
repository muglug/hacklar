namespace Hacklar\Test\Laravel\Image\Drivers;

use namespace HH\Lib\{Math, Str};
use type HH\Lib\Ref;
use type HackCompat\Image\{EditableImage, ImageBytes};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Image\Transformation;
use type Illuminate\Http\Testing\FileFactory;
use type Illuminate\Image\Drivers\GdDriver;
use type Illuminate\Image\{ImageException, ImagePipeline};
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
 * Port of laravel/framework tests/Image/Drivers/GdDriverTest.php.
 *
 * Hack differences:
 * - getimagesizefromstring() has no Hack declaration, so sizes are read
 *   with HackCompat\Image\ImageBytes::size().
 * - The custom transformation is a named class, its handler receives the
 *   Hack EditableImage in place of Intervention's ImageInterface, and the
 *   by-reference capture is an HH\Lib\Ref.
 * - The GD bundled with the pinned HHVM encodes only JPEG, PNG and GIF, so
 *   the webp, bmp and avif output cases (and the cover-and-webp case)
 *   assert the driver's ImageException; the avif input case, which needs
 *   imageavif(), is left out as upstream skips it without that function.
 * - The webp format-conversion case checks dimensions through PNG output.
 *
 * Left out by name:
 * - AVIF input, which needs imageavif() (upstream skips it without that
 *   function): test_processes_avif_input.
 */
final class GdDriverTest extends TestCase {

    public function test_processes_cover(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(200, 200);

        $result =
            $driver->process($contents, $this->pipeline(new Cover(100, 50)));

        self::assertSame(tuple(100, 50), $this->dimensionsOf($result));
    }

    public function test_processes_optimize_to_webp(): void {
        $this->assertCannotEncode('webp');
    }

    public function test_processes_optimize_to_jpeg(): void {
        $driver = new GdDriver();

        $result = $driver->process(
            $this->fakeImageContents(),
            $this->pipeline(null, 'jpg'),
        );

        self::assertSame(\IMAGETYPE_JPEG, $this->typeOf($result));
    }

    public function test_processes_optimize_to_png(): void {
        $driver = new GdDriver();

        $result = $driver->process(
            $this->fakeImageContents(),
            $this->pipeline(null, 'png'),
        );

        self::assertSame(\IMAGETYPE_PNG, $this->typeOf($result));
    }

    public function test_processes_optimize_to_gif(): void {
        $driver = new GdDriver();

        $result = $driver->process(
            $this->fakeImageContents(),
            $this->pipeline(null, 'gif'),
        );

        self::assertSame(\IMAGETYPE_GIF, $this->typeOf($result));
    }

    public function test_processes_optimize_to_avif(): void {
        $this->assertCannotEncode('avif');
    }

    public function test_processes_optimize_to_bmp(): void {
        $this->assertCannotEncode('bmp');
    }

    public function test_processes_cover_and_optimize_together(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(300, 300);

        self::assertThrows(
            ImageException::class,
            () ==> $driver->process(
                $contents,
                $this->pipeline(new Cover(75, 75), 'webp'),
            ),
            'The GD driver cannot encode [webp] images.',
        );

        $result = $driver->process(
            $contents,
            $this->pipeline(new Cover(75, 75), 'png'),
        );

        self::assertSame(tuple(75, 75), $this->dimensionsOf($result));
        self::assertSame(\IMAGETYPE_PNG, $this->typeOf($result));
    }

    public function test_processes_contain(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(400, 200);

        $result = $driver->process(
            $contents,
            $this->pipeline(new Contain(200, 200, '#ffffff')),
        );

        self::assertSame(tuple(200, 200), $this->dimensionsOf($result));
    }

    public function test_processes_contain_with_dominant_background(): void {
        $driver = new GdDriver();
        $contents = $this->solidColorImageContents(255, 0, 0, 400, 200);

        $result = $driver->process(
            $contents,
            $this->pipeline(new Contain(200, 200, 'dominant')),
        );

        self::assertSame(tuple(200, 200), $this->dimensionsOf($result));
    }

    public function test_dominant_color_returns_hex_for_solid_image(): void {
        $driver = new GdDriver();
        $contents = $this->solidColorImageContents(0, 128, 255);

        self::assertSame('#0080ff', $driver->dominantColor($contents));
    }

    public function test_dominant_color_ignores_alpha_channel(): void {
        $driver = new GdDriver();
        $contents = $this->semiTransparentColorImageContents(0, 128, 255, 128);

        self::assertSame('#0080ff', $driver->dominantColor($contents));
    }

    public function test_processes_crop(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(400, 200);

        $result = $driver->process(
            $contents,
            $this->pipeline(new Crop(100, 50, 10, 20)),
        );

        self::assertSame(tuple(100, 50), $this->dimensionsOf($result));
    }

    public function test_processes_resize(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(400, 200);

        $result =
            $driver->process($contents, $this->pipeline(new Resize(200, 200)));

        self::assertSame(tuple(200, 200), $this->dimensionsOf($result));
    }

    public function test_processes_rotate(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(100, 50);

        $result =
            $driver->process($contents, $this->pipeline(new Rotate(90.0)));

        self::assertSame(tuple(50, 100), $this->dimensionsOf($result));
    }

    public function test_processes_rotate_with_dominant_background(): void {
        $driver = new GdDriver();
        $contents = $this->solidColorImageContents(0, 255, 0, 100, 50);

        $result = $driver->process(
            $contents,
            $this->pipeline(new Rotate(45.0, 'dominant')),
        );

        self::assertNotEmpty($result);
        self::assertNotNull(ImageBytes::size($result));
    }

    public function test_processes_scale(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(400, 200);

        $result =
            $driver->process($contents, $this->pipeline(new Scale(200, 200)));

        self::assertSame(tuple(200, 100), $this->dimensionsOf($result));
    }

    public function test_processes_scale_width_only(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(400, 200);

        $result =
            $driver->process($contents, $this->pipeline(new Scale(200, null)));

        self::assertSame(tuple(200, 100), $this->dimensionsOf($result));
    }

    public function test_processes_scale_height_only(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(400, 200);

        $result =
            $driver->process($contents, $this->pipeline(new Scale(null, 100)));

        self::assertSame(tuple(200, 100), $this->dimensionsOf($result));
    }

    public function test_scale_does_not_upscale(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(100, 80);

        $result =
            $driver->process($contents, $this->pipeline(new Scale(800, 600)));

        self::assertSame(tuple(100, 80), $this->dimensionsOf($result));
    }

    public function test_format_conversion_preserves_dimensions(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(300, 200);

        $result = $driver->process($contents, $this->pipeline(null, 'png'));

        self::assertSame(tuple(300, 200), $this->dimensionsOf($result));
    }

    public function test_quality_preserves_dimensions(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(300, 200);

        $result = $driver->process($contents, $this->pipeline(null, null, 50));

        self::assertSame(tuple(300, 200), $this->dimensionsOf($result));
    }

    public function test_processes_orient(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(100, 100);

        $result = $driver->process($contents, $this->pipeline(new Orient()));

        self::assertSame(tuple(100, 100), $this->dimensionsOf($result));
    }

    public function test_processes_blur(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(100, 100);

        $result = $driver->process($contents, $this->pipeline(new Blur(10)));

        self::assertNotEmpty($result);
        self::assertNotSame($contents, $result);
    }

    public function test_processes_grayscale(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(100, 100);

        $result = $driver->process($contents, $this->pipeline(new Grayscale()));

        self::assertNotEmpty($result);
        self::assertNotSame($contents, $result);
    }

    public function test_processes_sharpen(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(100, 100);

        $result = $driver->process($contents, $this->pipeline(new Sharpen(10)));

        self::assertNotEmpty($result);
        self::assertNotSame($contents, $result);
    }

    public function test_processes_flip_vertically(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(100, 100);

        $result =
            $driver->process($contents, $this->pipeline(new FlipVertically()));

        self::assertNotEmpty($result);
    }

    public function test_processes_flip_horizontally(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(100, 100);

        $result = $driver->process(
            $contents,
            $this->pipeline(new FlipHorizontally()),
        );

        self::assertNotEmpty($result);
    }

    public function test_processes_custom_transformation(): void {
        $driver = new GdDriver();
        $transformation = new GdDriverTestTransformation();
        $received = new Ref<?Transformation>(null);

        $driver->transformUsing(
            GdDriverTestTransformation::class,
            (EditableImage $image, Transformation $transformation) ==> {
                $received->value = $transformation;

                return $image->scaleDown(50, 50);
            },
        );

        $result = $driver->process(
            $this->fakeImageContents(100, 100),
            $this->pipeline($transformation),
        );

        self::assertSame($transformation, $received->value);
        self::assertSame(tuple(50, 50), $this->dimensionsOf($result));
    }

    public function test_throws_for_unsupported_input_format(): void {
        $driver = new GdDriver();

        self::assertThrows(
            ImageException::class,
            () ==> $driver->process('not-an-image', new ImagePipeline()),
            'The image format [text/plain] is not supported.',
        );
    }

    public function test_returns_image_without_options(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(100, 100);

        $result = $driver->process($contents, new ImagePipeline());

        self::assertSame(tuple(100, 100), $this->dimensionsOf($result));
    }

    public function test_quality_affects_file_size(): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents(100, 100);

        $lowResult =
            $driver->process($contents, $this->pipeline(null, 'jpg', 1));
        $highResult =
            $driver->process($contents, $this->pipeline(null, 'jpg', 100));

        self::assertLessThan(Str\length($highResult), Str\length($lowResult));
    }

    public function test_ensure_requirements_passes(): void {
        $driver = new GdDriver();

        $driver->ensureRequirementsAreMet();

        self::assertTrue(true);
    }

    public function test_dimensions_returns_the_decoded_size(): void {
        $driver = new GdDriver();
        $contents = $driver->process(
            $this->fakeImageContents(320, 240),
            $this->pipeline(new Cover(200, 150), 'png'),
        );

        self::assertSame(tuple(200, 150), $driver->dimensions($contents));
    }

    private function assertCannotEncode(string $format): void {
        $driver = new GdDriver();
        $contents = $this->fakeImageContents();

        self::assertThrows(
            ImageException::class,
            () ==> $driver->process($contents, $this->pipeline(null, $format)),
            'The GD driver cannot encode ['.$format.'] images.',
        );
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
        $image = \imagecreatetruecolor($width, $height) as resource;
        $color = \imagecolorallocate($image, $red, $green, $blue) as int;
        \imagefill($image, 0, 0, $color);

        \ob_start();
        \imagepng($image);

        return \ob_get_clean() as string;
    }

    private function semiTransparentColorImageContents(
        int $red,
        int $green,
        int $blue,
        int $alpha,
    ): string {
        $image = \imagecreatetruecolor(100, 100) as resource;
        \imagesavealpha($image, true);
        // GD alpha runs 0 (opaque) to 127 (fully transparent), the inverse of a 0-255 alpha channel.
        $gdAlpha = (int)Math\round((255 - $alpha) / 255 * 127);
        $color = \imagecolorallocatealpha($image, $red, $green, $blue, $gdAlpha)
            as int;
        \imagefill($image, 0, 0, $color);

        \ob_start();
        \imagepng($image);

        return \ob_get_clean() as string;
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

final class GdDriverTestTransformation implements Transformation {}

<<__EntryPoint>>
async function laravel_image_drivers_gd_driver_test(): Awaitable<void> {
    await (new GdDriverTest())->run();
}
