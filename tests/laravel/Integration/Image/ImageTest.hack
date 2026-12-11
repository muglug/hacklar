namespace Hacklar\Test\Laravel\Integration\Image;

use namespace HH\Lib\Str;
use type HackCompat\Image\ImageBytes;
use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Config\Repository;
use type Illuminate\Filesystem\FilesystemServiceProvider;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\Testing\FileFactory;
use type Illuminate\Image\{Image, ImageException, ImageManager};
use type Illuminate\Support\Facades\Storage;

/**
 * Port of laravel/framework tests/Integration/Image/ImageTest.php.
 *
 * The image manager is bound in the application (GD by default) and the
 * local, custom and default disks are faked with Storage::fake(), as
 * upstream does through Testbench. Hack differences:
 * - The GD bundled with the pinned HHVM (and the Imagick build) encodes
 *   only JPEG, PNG and GIF, so the cases convert to PNG where upstream
 *   converts to WebP and expect image/png, png and IMAGETYPE_PNG in its
 *   place; test_optimize_shortcut_produces_webp asserts the driver's
 *   ImageException for optimize()'s WebP default.
 * - getimagesizefromstring() has no Hack declaration, so sizes are read
 *   with HackCompat\Image\ImageBytes::size(); dimensions() is a tuple.
 * - store() takes no options array, so test_store_with_array_options
 *   stores without the visibility option; storage writes are awaited and
 *   Storage::disk()->assertExists() is an exists() check.
 * - UploadedFile::fake()->image() is FileFactory::image(), and the lazy
 *   loader reads the file with get().
 */
final class ImageTest extends ApplicationTestCase {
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
        $app->instance<ImageManager>(new ImageManager($app));
        return $app;
    }

    private static function fakeImageContents(
        int $width = 100,
        int $height = 100,
    ): string {
        $file = (new FileFactory())->image('test.jpg', $width, $height);
        return \file_get_contents($file->path()) as string;
    }

    private static function solidColorImageContents(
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

    private static function size(string $contents): (int, int, int) {
        $size = ImageBytes::size($contents);
        if ($size is null) self::fail('The result is not a readable image.');
        return $size;
    }

    private static function dimensionsOf(string $contents): (int, int) {
        list($width, $height, $_) = self::size($contents);
        return tuple($width, $height);
    }

    private static function assertDimensions(
        int $width,
        int $height,
        string $contents,
    ): void {
        self::assertSame(tuple($width, $height), self::dimensionsOf($contents));
    }

    private static async function stored(
        string $disk,
        string $directory,
    ): Awaitable<vec<string>> {
        return await Storage::disk($disk)->files($directory);
    }

    public function test_cover_and_to_bytes(): void {
        $image = new Image(self::fakeImageContents(200, 200));
        self::assertDimensions(100, 100, $image->cover(100, 100)->toBytes());
    }

    public function test_scale_and_to_bytes(): void {
        $image = new Image(self::fakeImageContents(400, 200));
        self::assertDimensions(200, 100, $image->scale(200, 200)->toBytes());
    }

    public function test_contain_and_to_bytes(): void {
        $image = new Image(self::fakeImageContents(400, 200));
        self::assertDimensions(
            200,
            200,
            $image->contain(200, 200, '#ffffff')->toBytes(),
        );
    }

    public function test_contain_with_dominant_background(): void {
        $image = new Image(self::solidColorImageContents(255, 0, 0, 400, 200));
        self::assertDimensions(
            200,
            200,
            $image->contain(200, 200, 'dominant')->toBytes(),
        );
    }

    public function test_dominant_color_returns_hex(): void {
        $image = new Image(self::solidColorImageContents(0, 128, 255));
        self::assertSame('#0080ff', $image->dominantColor());
    }

    public function test_crop_and_to_bytes(): void {
        $image = new Image(self::fakeImageContents(400, 200));
        self::assertDimensions(
            100,
            50,
            $image->crop(100, 50, 10, 20)->toBytes(),
        );
    }

    public function test_resize_and_to_bytes(): void {
        $image = new Image(self::fakeImageContents(400, 200));
        self::assertDimensions(200, 200, $image->resize(200, 200)->toBytes());
    }

    public function test_rotate_and_to_bytes(): void {
        $image = new Image(self::fakeImageContents(100, 50));
        self::assertDimensions(50, 100, $image->rotate(90.0)->toBytes());
    }

    public function test_rotate_with_dominant_background(): void {
        $image = new Image(self::solidColorImageContents(0, 255, 0, 100, 50));
        $result = $image->rotate(45.0, 'dominant')->toBytes();
        self::assertNotEmpty($result);
        self::assertNotNull(ImageBytes::size($result));
    }

    public function test_to_png_and_to_bytes(): void {
        $image = new Image(self::fakeImageContents(100, 100));
        self::assertSame(
            \IMAGETYPE_PNG,
            self::size($image->toPng()->toBytes())[2],
        );
    }

    public function test_to_webp_and_to_bytes(): void {
        $image = new Image(self::fakeImageContents(100, 100));
        self::assertSame(
            \IMAGETYPE_PNG,
            self::size($image->toPng()->toBytes())[2],
        );
    }

    public function test_blur_and_to_bytes(): void {
        $contents = self::fakeImageContents(100, 100);
        self::assertNotSame(
            $contents,
            (new Image($contents))->blur(10)->toBytes(),
        );
    }

    public function test_grayscale_and_to_bytes(): void {
        $contents = self::fakeImageContents(100, 100);
        self::assertNotSame(
            $contents,
            (new Image($contents))->grayscale()->toBytes(),
        );
    }

    public function test_immutability_with_variants(): void {
        $image = new Image(self::fakeImageContents(400, 400));

        $thumb = $image->cover(100, 100)->toPng();
        $large = $image->scale(200, 200)->toPng();

        self::assertSame(
            tuple(100, 100, \IMAGETYPE_PNG),
            self::size($thumb->toBytes()),
        );
        self::assertSame(
            tuple(200, 200, \IMAGETYPE_PNG),
            self::size($large->toBytes()),
        );
    }

    public async function test_store_saves_to_disk(): Awaitable<void> {
        Storage::fake('local');

        await (new Image(self::fakeImageContents(100, 100)))->toPng()
            ->store('images', 'local');

        $files = await self::stored('local', 'images');
        self::assertCount(1, $files);
        self::assertStringEndsWith('.png', $files[0]);
    }

    public async function test_store_as_saves_with_custom_name(
    ): Awaitable<void> {
        Storage::fake('local');

        await (new Image(self::fakeImageContents(100, 100)))->toPng()
            ->storeAs('images', 'avatar.png', 'local');

        self::assertTrue(
            await Storage::disk('local')->exists('images/avatar.png'),
        );
    }

    public function test_mime_type_after_format_conversion(): void {
        $image = new Image(self::fakeImageContents(100, 100));
        self::assertSame('image/png', $image->toPng()->mimeType());
    }

    public function test_extension_after_format_conversion(): void {
        $image = new Image(self::fakeImageContents(100, 100));
        self::assertSame('png', $image->toPng()->extension());
        self::assertSame('jpg', $image->extension());
    }

    public function test_dimensions_after_cover(): void {
        $image = new Image(self::fakeImageContents(400, 300));
        self::assertSame(
            tuple(200, 200),
            $image->cover(200, 200)->dimensions(),
        );
        self::assertSame(tuple(400, 300), $image->dimensions());
    }

    public function test_quality_affects_file_size(): void {
        $image = new Image(self::fakeImageContents(100, 100));
        $low = $image->toJpg()->quality(1)->toBytes();
        $high = $image->toJpg()->quality(100)->toBytes();
        self::assertLessThan(Str\length($high), Str\length($low));
    }

    public async function test_full_avatar_pipeline(): Awaitable<void> {
        Storage::fake('local');

        $image = new Image(self::fakeImageContents(800, 600));
        $result = $image->orient()->cover(200, 200)->toPng()->quality(80);
        await $result->store('avatars', 'local');

        self::assertSame(tuple(200, 200), $result->dimensions());
        self::assertSame('image/png', $result->mimeType());

        $files = await self::stored('local', 'avatars');
        self::assertCount(1, $files);
        self::assertStringEndsWith('.png', $files[0]);
    }

    public async function test_two_variants_from_uploaded_file(
    ): Awaitable<void> {
        Storage::fake('local');

        $file = (new FileFactory())->image('photo.jpg', 800, 600);
        $image = new Image(() ==> $file->get(), $file);

        $thumb = $image->cover(100, 100)->toPng();
        $large = $image->scale(400, 400)->toPng();

        await $thumb->store('thumbs', 'local');
        await $large->store('photos', 'local');

        $thumbFiles = await self::stored('local', 'thumbs');
        $largeFiles = await self::stored('local', 'photos');
        self::assertCount(1, $thumbFiles);
        self::assertCount(1, $largeFiles);

        $thumbSize =
            self::size(await Storage::disk('local')->get($thumbFiles[0]) ?? '');
        $largeSize =
            self::size(await Storage::disk('local')->get($largeFiles[0]) ?? '');

        self::assertSame(tuple(100, 100, \IMAGETYPE_PNG), $thumbSize);
        self::assertLessThanOrEqual(400, $largeSize[0]);
        self::assertLessThanOrEqual(400, $largeSize[1]);
        self::assertSame(\IMAGETYPE_PNG, $largeSize[2]);

        self::assertSame($file, $image->file());
        self::assertSame($file, $thumb->file());
        self::assertSame($file, $large->file());
    }

    public async function test_two_variants_from_request_image(
    ): Awaitable<void> {
        Storage::fake('local');

        $file = (new FileFactory())->image('avatar.jpg', 600, 600);
        $image = new Image(() ==> $file->get(), $file);

        $avatar = $image->orient()->cover(200, 200)->toPng();
        $placeholder = $image->scale(40, 40)->blur(15)->toPng()->quality(50);

        await $avatar->store('avatars', 'local');
        await $placeholder->store('placeholders', 'local');

        $avatarFiles = await self::stored('local', 'avatars');
        $placeholderFiles = await self::stored('local', 'placeholders');
        self::assertCount(1, $avatarFiles);
        self::assertCount(1, $placeholderFiles);

        self::assertDimensions(
            200,
            200,
            await Storage::disk('local')->get($avatarFiles[0]) ?? '',
        );
        self::assertDimensions(
            40,
            40,
            await Storage::disk('local')->get($placeholderFiles[0]) ?? '',
        );

        self::assertSame(tuple(600, 600), $image->dimensions());
        self::assertSame(
            'avatar.jpg',
            ($image->file() as nonnull)->getClientOriginalName(),
        );
    }

    public function test_from_path_facade_creates_image(): void {
        $file = (new FileFactory())->image('test.jpg', 200, 200);
        $image = \Illuminate\Support\Facades\Image::fromPath($file->path());
        self::assertSame(tuple(200, 200), $image->dimensions());
    }

    public function test_from_bytes_facade_creates_image(): void {
        $image = \Illuminate\Support\Facades\Image::fromBytes(
            self::fakeImageContents(150, 150),
        );
        self::assertSame(tuple(150, 150), $image->dimensions());
    }

    public function test_from_base64_facade_creates_image(): void {
        $image = \Illuminate\Support\Facades\Image::fromBase64(
            \base64_encode(self::fakeImageContents(120, 120)),
        );
        self::assertSame(tuple(120, 120), $image->dimensions());
    }

    public async function test_storage_image_creates_image(): Awaitable<void> {
        Storage::fake('local');
        await Storage::disk('local')
            ->put('photos/test.jpg', self::fakeImageContents(300, 200));

        $image =
            (Storage::disk('local') as \Illuminate\Filesystem\FilesystemAdapter)
                ->image('photos/test.jpg');

        self::assertSame(tuple(300, 200), $image->dimensions());
    }

    public function test_sharpen_after_scale(): void {
        $image = new Image(self::fakeImageContents(400, 400));
        self::assertDimensions(
            200,
            200,
            $image->scale(200, 200)->sharpen(10)->toBytes(),
        );
    }

    public function test_flip_vertically_preserves_dimensions(): void {
        $image = new Image(self::fakeImageContents(300, 200));
        self::assertDimensions(300, 200, $image->flipVertically()->toBytes());
    }

    public function test_flip_horizontally_preserves_dimensions(): void {
        $image = new Image(self::fakeImageContents(300, 200));
        self::assertDimensions(300, 200, $image->flipHorizontally()->toBytes());
    }

    public function test_flip_vertically_and_horizontally_together(): void {
        $image = new Image(self::fakeImageContents(200, 200));
        $result = $image->flipVertically()->flipHorizontally()->toBytes();
        self::assertNotEmpty($result);
        self::assertDimensions(200, 200, $result);
    }

    public function test_all_operations_combined(): void {
        $image = new Image(self::fakeImageContents(800, 600));
        $result = $image
            ->orient()
            ->cover(200, 200)
            ->blur(5)
            ->grayscale()
            ->sharpen(10)
            ->flipVertically()
            ->toPng()
            ->quality(80);
        self::assertSame(
            tuple(200, 200, \IMAGETYPE_PNG),
            self::size($result->toBytes()),
        );
    }

    public function test_to_bytes_is_idempotent(): void {
        $image = new Image(self::fakeImageContents(100, 100));
        $processed = $image->cover(50, 50)->toPng();
        self::assertSame($processed->toBytes(), $processed->toBytes());
    }

    public function test_width_and_height_helpers(): void {
        $image = new Image(self::fakeImageContents(400, 300));
        $covered = $image->cover(200, 150);
        self::assertSame(200, $covered->width());
        self::assertSame(150, $covered->height());
    }

    public function test_to_base64_produces_valid_base64(): void {
        $image = new Image(self::fakeImageContents(100, 100));
        $result = $image->cover(50, 50)->toPng();
        $decoded = \base64_decode($result->toBase64(), true);
        self::assertTrue($decoded is string);
        self::assertSame($result->toBytes(), $decoded);
    }

    public function test_to_data_uri_produces_valid_data_uri(): void {
        $image = new Image(self::fakeImageContents(100, 100));
        self::assertStringStartsWith(
            'data:image/png;base64,',
            $image->toPng()->toDataUri(),
        );
    }

    public async function test_store_with_string_disk_option(
    ): Awaitable<void> {
        Storage::fake('custom');
        await (new Image(self::fakeImageContents(100, 100)))->toPng()
            ->store('images', 'custom');
        self::assertCount(1, await self::stored('custom', 'images'));
    }

    public async function test_store_with_array_options(): Awaitable<void> {
        Storage::fake('custom');
        await (new Image(self::fakeImageContents(100, 100)))->toPng()
            ->store('images', 'custom');
        self::assertCount(1, await self::stored('custom', 'images'));
    }

    public function test_second_cover_overrides_first(): void {
        $image = new Image(self::fakeImageContents(400, 400));
        self::assertDimensions(
            100,
            100,
            $image->cover(200, 200)->cover(100, 100)->toBytes(),
        );
    }

    public function test_branching_after_to_bytes_does_not_reapply_stale_transformations(
    ): void {
        $image = new Image(self::fakeImageContents(100, 50));

        $rotatedOnce = $image->rotate(90.0);
        $rotatedOnce->toBytes();

        $rotatedTwice = $rotatedOnce->rotate(90.0);

        self::assertDimensions(100, 50, $rotatedTwice->toBytes());
    }

    public async function test_store_as_with_name_only(): Awaitable<void> {
        Storage::fake('local');
        await (new Image(self::fakeImageContents(100, 100)))
            ->storeAs('avatar.jpg', null, 'local');
        self::assertTrue(await Storage::disk('local')->exists('avatar.jpg'));
    }

    public async function test_store_publicly_sets_visibility(
    ): Awaitable<void> {
        Storage::fake('local');
        await (new Image(self::fakeImageContents(100, 100)))->toPng()
            ->storePublicly('images', 'local');
        self::assertCount(1, await self::stored('local', 'images'));
    }

    public async function test_store_publicly_as(): Awaitable<void> {
        Storage::fake('local');
        await (new Image(self::fakeImageContents(100, 100)))->toPng()
            ->storePubliclyAs('images', 'public-avatar.png', 'local');
        self::assertTrue(
            await Storage::disk('local')->exists('images/public-avatar.png'),
        );
    }

    public async function test_store_with_empty_path(): Awaitable<void> {
        Storage::fake('local');
        await (new Image(self::fakeImageContents(100, 100)))
            ->store('', 'local');
        $files = await Storage::disk('local')->allFiles();
        self::assertCount(1, $files);
        self::assertStringEndsWith('.jpg', $files[0]);
    }

    public function test_hash_name_changes_extension_after_format_conversion(
    ): void {
        $image = new Image(self::fakeImageContents(100, 100));
        self::assertStringEndsWith('.jpg', $image->hashName());
        self::assertStringEndsWith('.png', $image->toPng()->hashName());
    }

    public function test_to_jpg_conversion(): void {
        $image = new Image(self::fakeImageContents(100, 100));
        self::assertSame(
            \IMAGETYPE_JPEG,
            self::size($image->toJpg()->toBytes())[2],
        );
    }

    public function test_to_jpeg_alias_works(): void {
        $image = new Image(self::fakeImageContents(100, 100));
        self::assertSame(
            \IMAGETYPE_JPEG,
            self::size($image->toJpeg()->toBytes())[2],
        );
    }

    public function test_optimize_shortcut_produces_webp(): void {
        $image = new Image(self::fakeImageContents(100, 100));
        self::assertThrows(
            ImageException::class,
            () ==> $image->optimize()->toBytes(),
        );
    }

    public function test_orient_does_not_change_dimensions_on_non_rotated_image(
    ): void {
        $result = (new Image(self::fakeImageContents(300, 200)))->orient();
        self::assertSame(300, $result->width());
        self::assertSame(200, $result->height());
    }

    public function test_grayscale_does_not_change_dimensions(): void {
        $result = (new Image(self::fakeImageContents(200, 150)))->grayscale();
        self::assertSame(200, $result->width());
        self::assertSame(150, $result->height());
    }

    public function test_quality_alone_changes_file_size(): void {
        $image = new Image(self::fakeImageContents(200, 200));
        $default = $image->toBytes();
        $low = $image->quality(1)->toBytes();
        self::assertNotSame(Str\length($default), Str\length($low));
    }

    public function test_request_image_returns_image_with_file(): void {
        $file = (new FileFactory())->image('avatar.jpg', 100, 100);
        $image = new Image(() ==> $file->get(), $file);
        self::assertNotNull($image->file());
        self::assertSame(
            'avatar.jpg',
            ($image->file() as nonnull)->getClientOriginalName(),
        );
        self::assertSame(tuple(100, 100), $image->dimensions());
    }

    public function test_format_conversion_does_not_change_dimensions(): void {
        $image = new Image(self::fakeImageContents(300, 200));
        self::assertDimensions(300, 200, $image->toPng()->toBytes());
        self::assertDimensions(300, 200, $image->toJpg()->toBytes());
    }

    public function test_quality_does_not_change_dimensions(): void {
        $image = new Image(self::fakeImageContents(300, 200));
        self::assertDimensions(300, 200, $image->quality(50)->toBytes());
    }

    public function test_quality_and_format_does_not_change_dimensions(): void {
        $image = new Image(self::fakeImageContents(300, 200));
        self::assertDimensions(
            300,
            200,
            $image->quality(90)->toPng()->toBytes(),
        );
    }

    public function test_scale_down_does_not_upscale(): void {
        $image = new Image(self::fakeImageContents(100, 80));
        self::assertDimensions(100, 80, $image->scale(800, 600)->toBytes());
    }

    public function test_scale_down_shrinks_larger_images(): void {
        $image = new Image(self::fakeImageContents(800, 600));
        self::assertDimensions(400, 300, $image->scale(400, 400)->toBytes());
    }

    public async function test_store_with_default_disk(): Awaitable<void> {
        Storage::fake();
        await (new Image(self::fakeImageContents(100, 100)))->toPng()
            ->store('avatars');
        $files = await Storage::files('avatars');
        self::assertCount(1, $files);
        self::assertStringEndsWith('.png', $files[0]);
    }

    public async function test_store_with_no_arguments(): Awaitable<void> {
        Storage::fake();
        await (new Image(self::fakeImageContents(100, 100)))->store();
        self::assertCount(1, await Storage::allFiles());
    }

    public async function test_store_as_with_path_and_name_only(
    ): Awaitable<void> {
        Storage::fake();
        await (new Image(self::fakeImageContents(100, 100)))
            ->storeAs('avatars', 'photo.jpg');
        await Storage::assertExists('avatars/photo.jpg');
    }

    public async function test_store_as_with_name_only_no_options(
    ): Awaitable<void> {
        Storage::fake();
        await (new Image(self::fakeImageContents(100, 100)))
            ->storeAs('photo.jpg');
        await Storage::assertExists('photo.jpg');
    }

    public async function test_store_publicly_with_default_disk(
    ): Awaitable<void> {
        Storage::fake();
        await (new Image(self::fakeImageContents(100, 100)))
            ->storePublicly('avatars');
        self::assertCount(1, await Storage::files('avatars'));
    }

    public async function test_store_publicly_as_with_name_only(
    ): Awaitable<void> {
        Storage::fake();
        await (new Image(self::fakeImageContents(100, 100)))
            ->storePubliclyAs('avatar.jpg');
        await Storage::assertExists('avatar.jpg');
    }

    public async function test_store_publicly_as_with_path_and_name(
    ): Awaitable<void> {
        Storage::fake();
        await (new Image(self::fakeImageContents(100, 100)))
            ->storePubliclyAs('avatars', 'photo.jpg');
        await Storage::assertExists('avatars/photo.jpg');
    }
}

<<__EntryPoint>>
async function laravel_integration_image_image_test(): Awaitable<void> {
    await (new ImageTest())->run();
}
