namespace Hacklar\Test\Laravel\Image;

use namespace HH\Lib\{C, Regex, Str};
use type HH\Lib\Ref;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Config\Repository;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Image\{
    Driver,
    Transformation,
    TransformationHandler,
};
use type Illuminate\Http\Testing\FileFactory;
use type Illuminate\Image\{
    Image,
    ImageException,
    ImageManager,
    ImageOutputOptions,
    ImagePipeline,
};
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

type ImageTestOptions = shape(
    'coverWidth' => ?int,
    'coverHeight' => ?int,
    'containWidth' => ?int,
    'containHeight' => ?int,
    'containBackground' => ?string,
    'cropWidth' => ?int,
    'cropHeight' => ?int,
    'cropX' => ?int,
    'cropY' => ?int,
    'resizeWidth' => ?int,
    'resizeHeight' => ?int,
    'rotateAngle' => ?float,
    'rotateBackground' => ?string,
    'scaleWidth' => ?int,
    'scaleHeight' => ?int,
    'orient' => ?bool,
    'blur' => ?int,
    'grayscale' => ?bool,
    'sharpen' => ?int,
    'flipVertically' => ?bool,
    'flipHorizontally' => ?bool,
    'format' => ?string,
    'quality' => ?int,
);

/**
 * Port of laravel/framework tests/Image/ImageTest.php.
 *
 * Hack differences:
 * - getOptions() collects the pipeline's transformations into a typed
 *   shape (ImageTestOptions) where upstream builds a stdClass; the
 *   protected pipeline, driver and processed properties are still read
 *   through reflection.
 * - dimensions() returns a tuple, rotate() takes a float angle, and named
 *   arguments become positional ones (resize(null, 800)).
 * - The lazy loader's by-reference flag is an HH\Lib\Ref.
 * - The HEIC drivers are a named class, bound through an ImageManager in
 *   a container keyed by class.
 * - Image implements StringishObject in place of Stringable, and the
 *   string cast is __toString().
 * - assertMatchesRegularExpression/assertStringStartsWith become
 *   Regex\matches()/Str\starts_with() checks; expectExceptionObject()'s
 *   message prefix match is a starts_with check.
 * - toResponse() takes any request; the cases pass null.
 * - Where upstream marks a case skipped (AVIF unrecognized by fileinfo,
 *   Imagick without JXL), the case returns early.
 */
final class ImageTest extends TestCase {

    public function test_cover_returns_new_instance(): void {
        $image = $this->makeImage();
        $result = $image->cover(100, 200);

        self::assertNotSame($image, $result);
    }

    public function test_scale_returns_new_instance(): void {
        $image = $this->makeImage();
        $result = $image->scale(800, 600);

        self::assertNotSame($image, $result);
    }

    public function test_contain_returns_new_instance(): void {
        $image = $this->makeImage();
        $result = $image->contain(800, 600);

        self::assertNotSame($image, $result);
    }

    public function test_crop_returns_new_instance(): void {
        $image = $this->makeImage();
        $result = $image->crop(100, 100);

        self::assertNotSame($image, $result);
    }

    public function test_resize_returns_new_instance(): void {
        $image = $this->makeImage();
        $result = $image->resize(800, 600);

        self::assertNotSame($image, $result);
    }

    public function test_rotate_returns_new_instance(): void {
        $image = $this->makeImage();
        $result = $image->rotate(90.0);

        self::assertNotSame($image, $result);
    }

    public function test_orient_returns_new_instance(): void {
        $image = $this->makeImage();
        $result = $image->orient();

        self::assertNotSame($image, $result);
    }

    public function test_blur_returns_new_instance(): void {
        $image = $this->makeImage();
        $result = $image->blur(10);

        self::assertNotSame($image, $result);
    }

    public function test_grayscale_returns_new_instance(): void {
        $image = $this->makeImage();
        $result = $image->grayscale();

        self::assertNotSame($image, $result);
    }

    public function test_optimize_returns_new_instance(): void {
        $image = $this->makeImage();
        $result = $image->optimize('webp');

        self::assertNotSame($image, $result);
    }

    public function test_quality_returns_new_instance(): void {
        $image = $this->makeImage();
        $result = $image->quality(80);

        self::assertNotSame($image, $result);
    }

    public function test_to_webp_returns_new_instance(): void {
        $image = $this->makeImage();

        self::assertNotSame($image, $image->toWebp());
    }

    public function test_to_jpg_returns_new_instance(): void {
        $image = $this->makeImage();

        self::assertNotSame($image, $image->toJpg());
    }

    public function test_to_png_returns_new_instance(): void {
        $image = $this->makeImage();

        self::assertNotSame($image, $image->toPng());
    }

    public function test_to_gif_returns_new_instance(): void {
        $image = $this->makeImage();

        self::assertNotSame($image, $image->toGif());
    }

    public function test_to_avif_returns_new_instance(): void {
        $image = $this->makeImage();

        self::assertNotSame($image, $image->toAvif());
    }

    public function test_to_heic_returns_new_instance(): void {
        $image = $this->makeImage();

        self::assertNotSame($image, $image->toHeic());
    }

    public function test_to_jxl_returns_new_instance(): void {
        $image = $this->makeImage();

        self::assertNotSame($image, $image->toJxl());
    }

    public function test_to_bmp_returns_new_instance(): void {
        $image = $this->makeImage();

        self::assertNotSame($image, $image->toBmp());
    }

    public function test_using_returns_new_instance(): void {
        $image = $this->makeImage();
        $result = $image->using('imagick');

        self::assertNotSame($image, $result);
    }

    public function test_original_is_not_mutated(): void {
        $image = $this->makeImage();
        $originalOptions = $this->getOptions($image);

        $image->cover(100, 100)->optimize('webp');

        self::assertEquals($originalOptions, $this->getOptions($image));
    }

    public function test_chained_operations_accumulate(): void {
        $image = $this->makeImage();
        $result = $image->cover(100, 100)->optimize('webp', 90)->blur(5);

        $options = $this->getOptions($result);

        self::assertSame(100, $options['coverWidth']);
        self::assertSame(100, $options['coverHeight']);
        self::assertSame('webp', $options['format']);
        self::assertSame(90, $options['quality']);
        self::assertSame(5, $options['blur']);
    }

    public function test_variants_from_same_source_are_independent(): void {
        $image = $this->makeImage();

        $thumb = $image->cover(100, 100);
        $large = $image->scale(800, 600);

        $thumbOptions = $this->getOptions($thumb);
        $largeOptions = $this->getOptions($large);

        self::assertSame(100, $thumbOptions['coverWidth']);
        self::assertNull($thumbOptions['scaleWidth']);

        self::assertNull($largeOptions['coverWidth']);
        self::assertSame(800, $largeOptions['scaleWidth']);
    }

    public function test_to_bytes_returns_string(): void {
        $contents = $this->fakeImageContents();
        $image = new Image($contents);

        self::assertSame($contents, $image->toBytes());
    }

    public function test_to_bytes_with_closure(): void {
        $contents = $this->fakeImageContents();
        $image = new Image(() ==> $contents);

        self::assertSame($contents, $image->toBytes());
    }

    public function test_closure_is_not_called_until_to_bytes(): void {
        $called = new Ref(false);

        $image = new Image(() ==> {
            $called->value = true;

            return $this->fakeImageContents();
        });

        self::assertFalse($called->value);

        $image->toBytes();

        self::assertTrue($called->value);
    }

    public function test_mime_type_detects_jpeg(): void {
        $image = new Image($this->fakeImageContents());

        self::assertSame('image/jpeg', $image->mimeType());
    }

    public function test_extension_returns_jpg_for_jpeg(): void {
        $image = new Image($this->fakeImageContents());

        self::assertSame('jpg', $image->extension());
    }

    public function test_extension_returns_avif_for_avif(): void {
        $imagick = new \Imagick();
        $imagick->newImage(10, 10, new \ImagickPixel('red'));
        $imagick->setImageFormat('avif');
        $contents = $imagick->getImageBlob();

        if (
            (new \finfo(\FILEINFO_MIME_TYPE))->buffer($contents) !==
                'image/avif'
        ) {
            // The installed fileinfo database does not recognize AVIF.
            return;
        }

        $image = new Image($contents);

        self::assertSame('avif', $image->extension());
    }

    public function test_extension_returns_jxl_for_jxl(): void {
        if (C\is_empty(\Imagick::queryFormats('JXL'))) {
            // The Imagick extension was not compiled with jxl support.
            return;
        }

        $imagick = new \Imagick();
        $imagick->newImage(10, 10, new \ImagickPixel('red'));
        $imagick->setImageFormat('jxl');
        $contents = $imagick->getImageBlob();

        $mimeType = (new \finfo(\FILEINFO_MIME_TYPE))->buffer($contents);

        if (!C\contains(vec['image/jxl', 'image/x-jxl'], $mimeType)) {
            // The installed fileinfo database does not recognize JXL.
            return;
        }

        $image = new Image($contents);

        self::assertSame('jxl', $image->extension());
    }

    public function test_dimensions_returns_width_and_height(): void {
        $image = new Image($this->fakeImageContents(300, 200));

        self::assertSame(tuple(300, 200), $image->dimensions());
    }

    public function test_dimensions_throws_when_dimensions_cannot_be_determined(
    ): void {
        $image = new Image('not-an-image');

        self::assertThrows(
            ImageException::class,
            () ==> $image->dimensions(),
            'Unable to determine the dimensions of the image.',
        );
    }

    public function test_dimensions_defers_to_the_driver_for_heic_images(
    ): void {
        $this->bindFakeDriver(new ImageTestHeicDriver(false));

        try {
            $image = (new Image($this->fakeImageContents()))->using('fake')
                ->cover(1, 1);

            self::assertSame(tuple(123, 45), $image->dimensions());
            self::assertSame(123, $image->width());
            self::assertSame(45, $image->height());
        } finally {
            Container::setInstance(null);
        }
    }

    public function test_dimensions_falls_back_to_native_reader_when_the_driver_cannot_decode_heic(
    ): void {
        $this->bindFakeDriver(new ImageTestHeicDriver(true));

        try {
            $image = (new Image($this->fakeImageContents()))->using('fake')
                ->cover(1, 1);

            self::assertThrows(
                ImageException::class,
                () ==> $image->dimensions(),
                'Unable to determine the dimensions of the image.',
            );
        } finally {
            Container::setInstance(null);
        }
    }

    public function test_hash_name_returns_name_with_extension(): void {
        $image = new Image($this->fakeImageContents());

        $name = $image->hashName();

        self::assertTrue(Regex\matches($name, re"/^[a-zA-Z0-9]{40}\.jpg$/"));
    }

    public function test_hash_name_with_path(): void {
        $image = new Image($this->fakeImageContents());

        $name = $image->hashName('avatars');

        self::assertTrue(Str\starts_with($name, 'avatars/'));
        self::assertTrue(
            Regex\matches($name, re"/^avatars\/[a-zA-Z0-9]{40}\.jpg$/"),
        );
    }

    public function test_file_returns_uploaded_file_when_provided(): void {
        $file = (new FileFactory())->image('avatar.jpg');
        $image = new Image(() ==> $file->get(), $file);

        self::assertSame($file, $image->file());
    }

    public function test_file_returns_null_when_not_provided(): void {
        $image = new Image($this->fakeImageContents());

        self::assertNull($image->file());
    }

    public function test_clone_preserves_uploaded_file(): void {
        $file = (new FileFactory())->image('avatar.jpg');
        $image = new Image(() ==> $file->get(), $file);

        $cloned = $image->cover(100, 100);

        self::assertSame($file, $cloned->file());
    }

    public function test_optimize_has_defaults(): void {
        $image = $this->makeImage();
        $result = $image->optimize();

        $options = $this->getOptions($result);

        self::assertSame('webp', $options['format']);
        self::assertSame(70, $options['quality']);
    }

    public function test_optimize_throws_for_unsupported_format(): void {
        $image = $this->makeImage();

        self::assertThrows(
            ImageException::class,
            () ==> {
                $image->optimize('tiff');
            },
            'The [tiff] format is not supported.',
        );
    }

    public function test_quality_sets_option(): void {
        $image = $this->makeImage();
        $result = $image->quality(60);

        self::assertSame(60, $this->getOptions($result)['quality']);
    }

    public function test_to_webp_sets_format(): void {
        $image = $this->makeImage();

        self::assertSame('webp', $this->getOptions($image->toWebp())['format']);
    }

    public function test_to_jpg_sets_format(): void {
        $image = $this->makeImage();

        self::assertSame('jpg', $this->getOptions($image->toJpg())['format']);
    }

    public function test_to_jpeg_is_alias_for_to_jpg(): void {
        $image = $this->makeImage();

        self::assertSame('jpg', $this->getOptions($image->toJpeg())['format']);
    }

    public function test_to_png_sets_format(): void {
        $image = $this->makeImage();

        self::assertSame('png', $this->getOptions($image->toPng())['format']);
    }

    public function test_to_gif_sets_format(): void {
        $image = $this->makeImage();

        self::assertSame('gif', $this->getOptions($image->toGif())['format']);
    }

    public function test_to_avif_sets_format(): void {
        $image = $this->makeImage();

        self::assertSame('avif', $this->getOptions($image->toAvif())['format']);
    }

    public function test_to_heic_sets_format(): void {
        $image = $this->makeImage();

        self::assertSame('heic', $this->getOptions($image->toHeic())['format']);
    }

    public function test_to_jxl_sets_format(): void {
        $image = $this->makeImage();

        self::assertSame('jxl', $this->getOptions($image->toJxl())['format']);
    }

    public function test_to_bmp_sets_format(): void {
        $image = $this->makeImage();

        self::assertSame('bmp', $this->getOptions($image->toBmp())['format']);
    }

    public function test_quality_survives_format_conversion(): void {
        $image = $this->makeImage();

        self::assertSame(
            50,
            $this->getOptions($image->quality(50)->toJpg())['quality'],
        );
        self::assertSame(
            90,
            $this->getOptions($image->quality(90)->toWebp())['quality'],
        );
    }

    public function test_format_and_quality_can_be_set_separately(): void {
        $image = $this->makeImage();
        $result = $image->toWebp()->quality(60);

        $options = $this->getOptions($result);

        self::assertSame('webp', $options['format']);
        self::assertSame(60, $options['quality']);
    }

    public function test_blur_has_default(): void {
        $image = $this->makeImage();
        $result = $image->blur();

        self::assertSame(5, $this->getOptions($result)['blur']);
    }

    public function test_sharpen_returns_new_instance(): void {
        $image = $this->makeImage();

        self::assertNotSame($image, $image->sharpen());
    }

    public function test_sharpen_sets_option(): void {
        $image = $this->makeImage();

        self::assertSame(20, $this->getOptions($image->sharpen(20))['sharpen']);
    }

    public function test_sharpen_has_default(): void {
        $image = $this->makeImage();

        self::assertSame(10, $this->getOptions($image->sharpen())['sharpen']);
    }

    public function test_flip_vertically_returns_new_instance(): void {
        $image = $this->makeImage();

        self::assertNotSame($image, $image->flipVertically());
    }

    public function test_flip_vertically_sets_option(): void {
        $image = $this->makeImage();

        self::assertTrue(
            $this->getOptions($image->flipVertically())['flipVertically'],
        );
    }

    public function test_flip_horizontally_returns_new_instance(): void {
        $image = $this->makeImage();

        self::assertNotSame($image, $image->flipHorizontally());
    }

    public function test_flip_horizontally_sets_option(): void {
        $image = $this->makeImage();

        self::assertTrue(
            $this->getOptions($image->flipHorizontally())['flipHorizontally'],
        );
    }

    public function test_width_returns_int(): void {
        $image = new Image($this->fakeImageContents(300, 200));

        self::assertSame(300, $image->width());
    }

    public function test_height_returns_int(): void {
        $image = new Image($this->fakeImageContents(300, 200));

        self::assertSame(200, $image->height());
    }

    public function test_to_base64_returns_encoded_string(): void {
        $contents = $this->fakeImageContents();
        $image = new Image($contents);

        self::assertSame(\base64_encode($contents), $image->toBase64());
    }

    public function test_to_data_uri_returns_data_uri(): void {
        $image = new Image($this->fakeImageContents());

        $dataUri = $image->toDataUri();

        self::assertTrue(Str\starts_with($dataUri, 'data:image/jpeg;base64,'));
    }

    public function test_driver_exception_is_wrapped_in_image_exception(
    ): void {
        $image = new Image($this->fakeImageContents());

        try {
            // Trigger a driver error by using a non-existent driver
            $image->using('nonexistent')->cover(100, 100)->toBytes();
        } catch (ImageException $e) {
            self::assertTrue(
                Str\starts_with($e->getMessage(), 'Failed to process image:'),
            );

            return;
        }

        self::fail('ImageException was not thrown.');
    }

    public function test_wrapped_exception_preserves_original(): void {
        $image = new Image($this->fakeImageContents());

        try {
            $image->using('nonexistent')->cover(100, 100)->toBytes();
        } catch (ImageException $e) {
            self::assertNotNull($e->getPrevious());

            return;
        }

        self::fail('ImageException was not thrown.');
    }

    public function test_to_bytes_returns_same_result_on_multiple_calls(
    ): void {
        $image = new Image($this->fakeImageContents());

        $first = $image->toBytes();
        $second = $image->toBytes();

        self::assertSame($first, $second);
    }

    public function test_to_bytes_without_operations_returns_original(): void {
        $contents = $this->fakeImageContents();
        $image = new Image($contents);

        self::assertSame($contents, $image->toBytes());
    }

    public function test_has_changes_with_only_quality_set(): void {
        $image = $this->makeImage();
        $result = $image->quality(50);

        self::assertTrue($this->getPipeline($result)->hasChanges());
    }

    public function test_clone_does_not_share_hash_name_cache(): void {
        $image = $this->makeImage();
        $name1 = $image->hashName();

        $_clone = $image->blur(1);
        $name2 = $image->hashName();

        // Same instance returns cached name
        self::assertSame($name1, $name2);
    }

    public function test_hash_name_is_consistent_on_same_instance(): void {
        $image = $this->makeImage();

        self::assertSame($image->hashName(), $image->hashName());
    }

    public function test_flip_alias_sets_vertical_option(): void {
        $image = $this->makeImage();

        self::assertTrue($this->getOptions($image->flip())['flipVertically']);
    }

    public function test_flop_alias_sets_horizontal_option(): void {
        $image = $this->makeImage();

        self::assertTrue($this->getOptions($image->flop())['flipHorizontally']);
    }

    public function test_flip_vertically_and_horizontally_together(): void {
        $image = $this->makeImage();
        $result = $image->flipVertically()->flipHorizontally();

        self::assertTrue($this->getOptions($result)['flipVertically']);
        self::assertTrue($this->getOptions($result)['flipHorizontally']);
    }

    public function test_multiple_operations_chained(): void {
        $image = $this->makeImage();
        $result = $image->orient()
            ->cover(200, 200)
            ->blur(10)
            ->grayscale()
            ->sharpen(5)
            ->toWebp()
            ->quality(75);

        $options = $this->getOptions($result);

        self::assertTrue($options['orient']);
        self::assertSame(200, $options['coverWidth']);
        self::assertSame(200, $options['coverHeight']);
        self::assertSame(10, $options['blur']);
        self::assertTrue($options['grayscale']);
        self::assertSame(5, $options['sharpen']);
        self::assertSame('webp', $options['format']);
        self::assertSame(75, $options['quality']);
    }

    public function test_later_operation_overrides_earlier(): void {
        $image = $this->makeImage();
        $result = $image->cover(200, 200)->cover(100, 100);

        $options = $this->getOptions($result);

        self::assertSame(100, $options['coverWidth']);
        self::assertSame(100, $options['coverHeight']);
    }

    public function test_extension_returns_bin_for_unknown_mime(): void {
        $image = new Image('not-an-image');

        self::assertSame('bin', $image->extension());
    }

    public function test_file_returns_null_for_non_upload(): void {
        $image = Image::class;
        $instance = new $image($this->fakeImageContents());

        self::assertNull($instance->file());
    }

    public function test_using_gd_shortcut(): void {
        $image = $this->makeImage();
        $result = $image->usingGd();

        $driver = $this->property($result, 'driver');

        self::assertSame('gd', $driver);
    }

    public function test_using_imagick_shortcut(): void {
        $image = $this->makeImage();
        $result = $image->usingImagick();

        $driver = $this->property($result, 'driver');

        self::assertSame('imagick', $driver);
    }

    public function test_dimensions_on_tiny_image(): void {
        $image = new Image($this->fakeImageContents(1, 1));

        self::assertSame(vec[1, 1], $image->dimensions());
        self::assertSame(1, $image->width());
        self::assertSame(1, $image->height());
    }

    public function test_to_data_uri_contains_valid_base64(): void {
        $image = new Image($this->fakeImageContents());

        $dataUri = $image->toDataUri();
        $base64Part = Str\slice($dataUri, (Str\search($dataUri, ',') ?? 0) + 1);

        self::assertTrue(\base64_decode($base64Part, true) is string);
    }

    public function test_optimize_throws_for_jpg_with_wrong_spelling(): void {
        $image = $this->makeImage();

        self::assertThrows(
            ImageException::class,
            () ==> {
                $image->optimize('jpge');
            },
            'The [jpge] format is not supported.',
        );
    }

    public function test_optimize_allows_png(): void {
        $result = $this->makeImage()->optimize('png');

        self::assertSame('png', $this->getOptions($result)['format']);
    }

    public function test_serialization_throws_exception(): void {
        $image = new Image($this->fakeImageContents());

        self::assertThrows(
            ImageException::class,
            () ==> {
                \serialize($image);
            },
            'Images cannot be serialized. Store the image first and serialize the path instead.',
        );
    }

    public function test_image_pipeline_has_no_changes_by_default(): void {
        $pipeline = new ImagePipeline();

        self::assertFalse($pipeline->hasChanges());
    }

    public function test_image_pipeline_has_changes_with_zero_quality(): void {
        $pipeline = new ImagePipeline();
        $pipeline->output->quality = 0;

        self::assertTrue($pipeline->hasChanges());
    }

    public function test_image_pipeline_has_changes_with_zero_blur(): void {
        $pipeline = new ImagePipeline();
        $pipeline->add(new Blur(0));

        self::assertTrue($pipeline->hasChanges());
    }

    public function test_image_pipeline_has_changes_with_zero_sharpen(): void {
        $pipeline = new ImagePipeline();
        $pipeline->add(new Sharpen(0));

        self::assertTrue($pipeline->hasChanges());
    }

    public function test_image_output_options_default_quality_constant(): void {
        self::assertSame(70, ImageOutputOptions::DEFAULT_QUALITY);
    }

    public function test_cover_sets_both_dimensions(): void {
        $image = $this->makeImage();
        $result = $image->cover(300, 150);

        $options = $this->getOptions($result);

        self::assertSame(300, $options['coverWidth']);
        self::assertSame(150, $options['coverHeight']);
    }

    public function test_scale_sets_both_dimensions(): void {
        $image = $this->makeImage();
        $result = $image->scale(1200, 800);

        $options = $this->getOptions($result);

        self::assertSame(1200, $options['scaleWidth']);
        self::assertSame(800, $options['scaleHeight']);
    }

    public function test_contain_sets_dimensions_and_background(): void {
        $image = $this->makeImage();
        $result = $image->contain(1200, 800, '#ffffff');

        $options = $this->getOptions($result);

        self::assertSame(1200, $options['containWidth']);
        self::assertSame(800, $options['containHeight']);
        self::assertSame('#ffffff', $options['containBackground']);
    }

    public function test_contain_sets_dominant_background(): void {
        $image = $this->makeImage();
        $result = $image->contain(1200, 800, 'dominant');

        $options = $this->getOptions($result);

        self::assertSame(1200, $options['containWidth']);
        self::assertSame(800, $options['containHeight']);
        self::assertSame('dominant', $options['containBackground']);
    }

    public function test_crop_sets_dimensions_and_position(): void {
        $image = $this->makeImage();
        $result = $image->crop(300, 200, 10, 20);

        $options = $this->getOptions($result);

        self::assertSame(300, $options['cropWidth']);
        self::assertSame(200, $options['cropHeight']);
        self::assertSame(10, $options['cropX']);
        self::assertSame(20, $options['cropY']);
    }

    public function test_resize_sets_both_dimensions(): void {
        $image = $this->makeImage();
        $result = $image->resize(1200, 800);

        $options = $this->getOptions($result);

        self::assertSame(1200, $options['resizeWidth']);
        self::assertSame(800, $options['resizeHeight']);
    }

    public function test_resize_sets_width_only(): void {
        $image = $this->makeImage();
        $result = $image->resize(1200);

        $options = $this->getOptions($result);

        self::assertSame(1200, $options['resizeWidth']);
        self::assertNull($options['resizeHeight']);
    }

    public function test_resize_sets_height_only(): void {
        $image = $this->makeImage();
        $result = $image->resize(null, 800);

        $options = $this->getOptions($result);

        self::assertNull($options['resizeWidth']);
        self::assertSame(800, $options['resizeHeight']);
    }

    public function test_resize_requires_at_least_one_dimension(): void {
        self::assertThrows(
            ImageException::class,
            () ==> {
                $this->makeImage()->resize();
            },
            'At least one resize dimension must be specified.',
        );
    }

    public function test_rotate_sets_angle_and_background(): void {
        $image = $this->makeImage();
        $result = $image->rotate(90.0, '#ffffff');

        $options = $this->getOptions($result);

        self::assertSame(90.0, $options['rotateAngle']);
        self::assertSame('#ffffff', $options['rotateBackground']);
    }

    public function test_rotate_sets_dominant_background(): void {
        $image = $this->makeImage();
        $result = $image->rotate(45.0, 'dominant');

        $options = $this->getOptions($result);

        self::assertSame(45.0, $options['rotateAngle']);
        self::assertSame('dominant', $options['rotateBackground']);
    }

    public function test_scale_sets_width_only(): void {
        $image = $this->makeImage();
        $result = $image->scale(1200);

        $options = $this->getOptions($result);

        self::assertSame(1200, $options['scaleWidth']);
        self::assertNull($options['scaleHeight']);
    }

    public function test_scale_sets_height_only(): void {
        $image = $this->makeImage();
        $result = $image->scale(null, 800);

        $options = $this->getOptions($result);

        self::assertNull($options['scaleWidth']);
        self::assertSame(800, $options['scaleHeight']);
    }

    public function test_scale_requires_at_least_one_dimension(): void {
        self::assertThrows(
            ImageException::class,
            () ==> {
                $this->makeImage()->scale();
            },
            'At least one scale dimension must be specified.',
        );
    }

    public function test_orient_sets_option(): void {
        $image = $this->makeImage();
        $result = $image->orient();

        self::assertTrue($this->getOptions($result)['orient']);
    }

    public function test_optimize_sets_both_format_and_quality(): void {
        $image = $this->makeImage();
        $result = $image->optimize('jpg', 90);

        $options = $this->getOptions($result);

        self::assertSame('jpg', $options['format']);
        self::assertSame(90, $options['quality']);
    }

    public function test_optimize_allows_gif(): void {
        $result = $this->makeImage()->optimize('gif');

        self::assertSame('gif', $this->getOptions($result)['format']);
    }

    public function test_optimize_allows_avif(): void {
        $result = $this->makeImage()->optimize('avif');

        self::assertSame('avif', $this->getOptions($result)['format']);
    }

    public function test_optimize_allows_heic(): void {
        $result = $this->makeImage()->optimize('heic');

        self::assertSame('heic', $this->getOptions($result)['format']);
    }

    public function test_optimize_allows_jxl(): void {
        $result = $this->makeImage()->optimize('jxl');

        self::assertSame('jxl', $this->getOptions($result)['format']);
    }

    public function test_optimize_normalizes_heif_to_heic(): void {
        $result = $this->makeImage()->optimize('heif');

        self::assertSame('heic', $this->getOptions($result)['format']);
    }

    public function test_optimize_allows_jpeg_spelling(): void {
        $image = $this->makeImage();
        $result = $image->optimize('jpeg', 90);

        self::assertSame('jpeg', $this->getOptions($result)['format']);
    }

    public function test_scale_does_not_set_cover(): void {
        $image = $this->makeImage();
        $result = $image->scale(800, 600);

        $options = $this->getOptions($result);

        self::assertNull($options['coverWidth']);
        self::assertNull($options['coverHeight']);
    }

    public function test_cover_does_not_set_scale(): void {
        $image = $this->makeImage();
        $result = $image->cover(200, 200);

        $options = $this->getOptions($result);

        self::assertNull($options['scaleWidth']);
        self::assertNull($options['scaleHeight']);
    }

    public function test_three_variants_from_same_source(): void {
        $image = $this->makeImage();

        $a = $image->cover(100, 100);
        $b = $image->scale(800, 600);
        $c = $image->blur(10);

        self::assertSame(100, $this->getOptions($a)['coverWidth']);
        self::assertNull($this->getOptions($a)['scaleWidth']);
        self::assertNull($this->getOptions($a)['blur']);

        self::assertNull($this->getOptions($b)['coverWidth']);
        self::assertSame(800, $this->getOptions($b)['scaleWidth']);
        self::assertNull($this->getOptions($b)['blur']);

        self::assertNull($this->getOptions($c)['coverWidth']);
        self::assertNull($this->getOptions($c)['scaleWidth']);
        self::assertSame(10, $this->getOptions($c)['blur']);
    }

    public function test_clone_resets_processed_flag(): void {
        $image = $this->makeImage();
        $clone = $image->cover(100, 100);

        $processed = $this->property($clone, 'processed');

        self::assertFalse($processed);
    }

    public function test_using_sets_driver_string(): void {
        $image = $this->makeImage();
        $result = $image->using('custom-driver');

        $driver = $this->property($result, 'driver');

        self::assertSame('custom-driver', $driver);
    }

    public function test_implements_stringable(): void {
        $image = new Image($this->fakeImageContents());

        self::assertInstanceOf(\StringishObject::class, $image);
    }

    public function test_implements_responsable(): void {
        $image = new Image($this->fakeImageContents());

        self::assertInstanceOf(
            \Illuminate\Contracts\Support\Responsable::class,
            $image,
        );
    }

    public function test_to_string_returns_data_uri(): void {
        $image = new Image($this->fakeImageContents());

        self::assertSame($image->toDataUri(), $image->toString());
    }

    public function test_magic_to_string_returns_data_uri(): void {
        $image = new Image($this->fakeImageContents());

        self::assertSame($image->toDataUri(), $image->__toString());
    }

    public function test_image_exception_extends_runtime_exception(): void {
        $exception = new ImageException('test');

        self::assertInstanceOf(\RuntimeException::class, $exception);
    }

    public function test_to_response_returns_response_with_image_bytes(): void {
        $contents = $this->fakeImageContents();
        $image = new Image($contents);

        $response = $image->toResponse(null);

        self::assertInstanceOf(\Illuminate\Http\Response::class, $response);
        self::assertSame($contents, $response->getContent());
        self::assertSame(200, $response->getStatusCode());
    }

    public function test_to_response_sets_content_type_header(): void {
        $image = new Image($this->fakeImageContents());

        $response = $image->toResponse(null);

        self::assertSame(
            'image/jpeg',
            $response->headers['Content-Type'] ?? null,
        );
    }

    private function bindFakeDriver(Driver $driver): void {
        $container = new Container();
        $container->instance<Repository>(
            new Repository(dict['images' => dict['default' => 'fake']]),
        );

        $manager = new ImageManager($container);
        $manager->extend(
            'fake',
            (\Illuminate\Contracts\Container\Container $_app) ==> $driver,
        );
        $container->instance<ImageManager>($manager);

        Container::setInstance($container);
    }

    private function makeImage(): Image {
        return new Image($this->fakeImageContents());
    }

    private function fakeImageContents(
        int $width = 100,
        int $height = 100,
    ): string {
        $file = (new FileFactory())->image('test.jpg', $width, $height);

        return \file_get_contents($file->path()) as string;
    }

    // The pipeline's options, read through reflection as upstream does.
    private function getOptions(Image $image): ImageTestOptions {
        $pipeline = $this->getPipeline($image);

        $options = shape(
            'coverWidth' => null,
            'coverHeight' => null,
            'containWidth' => null,
            'containHeight' => null,
            'containBackground' => null,
            'cropWidth' => null,
            'cropHeight' => null,
            'cropX' => null,
            'cropY' => null,
            'resizeWidth' => null,
            'resizeHeight' => null,
            'rotateAngle' => null,
            'rotateBackground' => null,
            'scaleWidth' => null,
            'scaleHeight' => null,
            'orient' => null,
            'blur' => null,
            'grayscale' => null,
            'sharpen' => null,
            'flipVertically' => null,
            'flipHorizontally' => null,
            'format' => $pipeline->output->format,
            'quality' => $pipeline->output->quality,
        );

        foreach ($pipeline->transformations as $transformation) {
            if ($transformation is Cover) {
                $options['coverWidth'] = $transformation->width;
                $options['coverHeight'] = $transformation->height;
            } else if ($transformation is Contain) {
                $options['containWidth'] = $transformation->width;
                $options['containHeight'] = $transformation->height;
                $options['containBackground'] = $transformation->background;
            } else if ($transformation is Crop) {
                $options['cropWidth'] = $transformation->width;
                $options['cropHeight'] = $transformation->height;
                $options['cropX'] = $transformation->x;
                $options['cropY'] = $transformation->y;
            } else if ($transformation is Resize) {
                $options['resizeWidth'] = $transformation->width;
                $options['resizeHeight'] = $transformation->height;
            } else if ($transformation is Rotate) {
                $options['rotateAngle'] = $transformation->angle;
                $options['rotateBackground'] = $transformation->background;
            } else if ($transformation is Scale) {
                $options['scaleWidth'] = $transformation->width;
                $options['scaleHeight'] = $transformation->height;
            } else if ($transformation is Orient) {
                $options['orient'] = true;
            } else if ($transformation is Blur) {
                $options['blur'] = $transformation->amount;
            } else if ($transformation is Grayscale) {
                $options['grayscale'] = true;
            } else if ($transformation is Sharpen) {
                $options['sharpen'] = $transformation->amount;
            } else if ($transformation is FlipVertically) {
                $options['flipVertically'] = true;
            } else if ($transformation is FlipHorizontally) {
                $options['flipHorizontally'] = true;
            }
        }

        return $options;
    }

    private function getPipeline(Image $image): ImagePipeline {
        return $this->property($image, 'pipeline') as ImagePipeline;
    }

    private function property(Image $image, string $name): mixed {
        $property = new \ReflectionProperty($image, $name);
        $property->setAccessible(true);

        return $property->getValue($image);
    }
}

// A driver whose output finfo reports as image/heic but the native size
// reader cannot read; its dimensions() answers 123x45 or throws.
final class ImageTestHeicDriver implements Driver {
    public function __construct(private bool $throws) {}

    public function process(
        string $_contents,
        ImagePipeline $_pipeline,
    ): string {
        // Bytes that finfo reports as image/heic but getimagesizefromstring() cannot read.
        return "\x00\x00\x00\x18ftypheic\x00\x00\x00\x00mif1heic";
    }

    public function dimensions(string $_contents): (int, int) {
        if ($this->throws) {
            throw new ImageException('The driver cannot decode this image.');
        }

        return tuple(123, 45);
    }

    public function dominantColor(string $_contents): string {
        return '#000000';
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function transformUsing(
        classname<Transformation> $_transformation,
        TransformationHandler $_callback,
    ): this {
        return $this;
    }
}

<<__EntryPoint>>
async function laravel_image_image_test(): Awaitable<void> {
    await (new ImageTest())->run();
}
