namespace Illuminate\Image;

use namespace HH\Lib\{C, Str};
use type HackCompat\Image\ImageBytes;
use type HH\Lib\Ref;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Image\{Driver, Transformation};
use type Illuminate\Filesystem\FilesystemManager;
use type Illuminate\Http\{Response, UploadedFile};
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
use type Illuminate\Support\Str as SupportStr;

// The image contents, or a lazy loader that resolves them.
case type ImageContents = string | (function(): string);

// Laravel's Illuminate\Image\Image. Hack differences:
// - The lazy loader is shared by clones through a Ref cell where Laravel
//   uses a static variable in a closure.
// - mimeType(), dimensions() and dominantColor() cache per instance in
//   properties (reset on clone) where Laravel uses once().
// - The store methods are async because storage disks are, and take no
//   options: a disk write has no visibility or other options, so the
//   Publicly variants store as the plain ones do. They resolve the
//   FilesystemManager from the container.
// - The driver resolves as the container's ImageManager (Laravel's
//   "image" binding).
// - when()/unless() return the callback's result, as Laravel's
//   Conditionable does, so the immutable clones they make are kept;
//   Macroable is not ported.
// - Serializing throws from __sleep() (Laravel's __serialize).
// - toBytes() wraps driver Exceptions; Hack's exceptions take only an
//   Exception as their previous, so Errors pass through unwrapped.
final class Image
    implements \StringishObject, \Illuminate\Contracts\Support\Responsable {
    // The image processing pipeline.
    protected ImagePipeline $pipeline;

    // The driver override.
    protected ?string $driver = null;

    // The image contents, or a lazy loader that resolves them.
    protected ImageContents $contents;

    // Whether the image has been processed.
    protected bool $processed = false;

    // The cached hash name.
    protected ?string $hashName = null;

    // The cached MIME type, dimensions and dominant color, as Laravel's
    // once() keeps them.
    private ?string $cachedMimeType = null;
    private ?(int, int) $cachedDimensions = null;
    private ?string $cachedDominantColor = null;

    // Create a new image instance.
    public function __construct(
        ImageContents $contents,
        protected ?UploadedFile $file = null,
    ) {
        $this->contents =
            $contents is string ? $contents : self::resolveOnce($contents);

        $this->pipeline = new ImagePipeline();
    }

    // Wrap a lazy contents loader so it is invoked at most once, even
    // across clones.
    protected static function resolveOnce(
        (function(): string) $loader,
    ): (function(): string) {
        $cell = new Ref(null);

        return () ==> {
            $contents = $cell->value;
            if ($contents is null) {
                $contents = $loader();
                $cell->value = $contents;
            }

            return $contents;
        };
    }

    // Set the cover dimensions.
    public function cover(int $width, int $height): this {
        return $this->transform(
            new Cover(self::atLeastOne($width), self::atLeastOne($height)),
        );
    }

    // Set the contain dimensions.
    public function contain(
        int $width,
        int $height,
        ?string $background = null,
    ): this {
        return $this->transform(new Contain(
            self::atLeastOne($width),
            self::atLeastOne($height),
            $background,
        ));
    }

    // Crop the image to the given dimensions and position.
    public function crop(
        int $width,
        int $height,
        int $x = 0,
        int $y = 0,
    ): this {
        return $this->transform(new Crop(
            self::atLeastOne($width),
            self::atLeastOne($height),
            $x,
            $y,
        ));
    }

    // Resize the image to the given dimensions.
    public function resize(?int $width = null, ?int $height = null): this {
        if ($width is null && $height is null) {
            throw new ImageException(
                'At least one resize dimension must be specified.',
            );
        }

        return $this->transform(new Resize(
            $width is null ? null : self::atLeastOne($width),
            $height is null ? null : self::atLeastOne($height),
        ));
    }

    // Rotate the image clockwise by the given angle.
    public function rotate(float $angle, ?string $background = null): this {
        return $this->transform(new Rotate($angle, $background));
    }

    // Set the scale dimensions.
    public function scale(?int $width = null, ?int $height = null): this {
        if ($width is null && $height is null) {
            throw new ImageException(
                'At least one scale dimension must be specified.',
            );
        }

        return $this->transform(new Scale(
            $width is null ? null : self::atLeastOne($width),
            $height is null ? null : self::atLeastOne($height),
        ));
    }

    // Auto-orient the image based on EXIF data.
    public function orient(): this {
        return $this->transform(new Orient());
    }

    // Apply a blur effect.
    public function blur(int $amount = 5): this {
        return $this->transform(new Blur(self::percent($amount)));
    }

    // Convert the image to grayscale.
    public function grayscale(): this {
        return $this->transform(new Grayscale());
    }

    // Sharpen the image.
    public function sharpen(int $amount = 10): this {
        return $this->transform(new Sharpen(self::percent($amount)));
    }

    // Flip the image vertically.
    public function flipVertically(): this {
        return $this->transform(new FlipVertically());
    }

    // Flip the image horizontally.
    public function flipHorizontally(): this {
        return $this->transform(new FlipHorizontally());
    }

    // Flip the image vertically.
    public function flip(): this {
        return $this->flipVertically();
    }

    // Flip the image horizontally.
    public function flop(): this {
        return $this->flipHorizontally();
    }

    // Add a transformation to the image pipeline.
    public function transform(Transformation $transformation): this {
        return
            $this->withClone($image ==> $image->pipeline->add($transformation));
    }

    // Set the optimization options.
    public function optimize(
        string $format = 'webp',
        int $quality = ImageOutputOptions::DEFAULT_QUALITY,
    ): this {
        return $this->toFormat($format)->quality($quality);
    }

    // Set the output quality.
    public function quality(int $quality): this {
        $quality = $quality < 1 ? 1 : ($quality > 100 ? 100 : $quality);

        return $this->withOutput($output ==> {
            $output->quality = $quality;
        });
    }

    // Convert the image to WebP format.
    public function toWebp(): this {
        return $this->toFormat('webp');
    }

    // Convert the image to JPEG format.
    public function toJpg(): this {
        return $this->toFormat('jpg');
    }

    // Convert the image to JPEG format.
    public function toJpeg(): this {
        return $this->toJpg();
    }

    // Convert the image to PNG format.
    public function toPng(): this {
        return $this->toFormat('png');
    }

    // Convert the image to GIF format.
    public function toGif(): this {
        return $this->toFormat('gif');
    }

    // Convert the image to AVIF format.
    public function toAvif(): this {
        return $this->toFormat('avif');
    }

    // Convert the image to HEIC format.
    public function toHeic(): this {
        return $this->toFormat('heic');
    }

    // Convert the image to JPEG XL format.
    public function toJxl(): this {
        return $this->toFormat('jxl');
    }

    // Convert the image to BMP format.
    public function toBmp(): this {
        return $this->toFormat('bmp');
    }

    // Set the output format.
    public function toFormat(string $format): this {
        if (
            !C\contains(
                vec[
                    'webp',
                    'jpg',
                    'jpeg',
                    'png',
                    'gif',
                    'avif',
                    'heic',
                    'heif',
                    'jxl',
                    'bmp',
                ],
                $format,
            )
        ) {
            throw new ImageException(
                'The ['.$format.'] format is not supported.',
            );
        }

        $format = $format === 'heif' ? 'heic' : $format;

        return $this->withOutput($output ==> {
            $output->format = $format;
        });
    }

    // Store the processed image on a filesystem disk.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API: the stored path. */
    public function store(
        string $path = '',
        ?string $disk = null,
    ): Awaitable<string> {
        return $this->storeAs($path, $this->hashName(), $disk);
    }

    // Store the processed image on a filesystem disk with public
    // visibility; disks have no per-file visibility here.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API: the stored path. */
    public function storePublicly(
        string $path = '',
        ?string $disk = null,
    ): Awaitable<string> {
        return $this->storeAs($path, $this->hashName(), $disk);
    }

    // Store the processed image on a filesystem disk with a given name.
    public async function storeAs(
        string $path,
        ?string $name = null,
        ?string $disk = null,
    ): Awaitable<string> {
        if ($name is null) {
            $name = $path;
            $path = '';
        }

        $path = Str\trim($path.'/'.$name, '/');

        await Container::getInstance()
            ->get<FilesystemManager>()
            ->disk($disk)
            ->write($path, $this->toBytes());

        return $path;
    }

    // Store the processed image on a filesystem disk with public visibility
    // and a given name; disks have no per-file visibility here.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API: the stored path. */
    public function storePubliclyAs(
        string $path,
        ?string $name = null,
        ?string $disk = null,
    ): Awaitable<string> {
        return $this->storeAs($path, $name, $disk);
    }

    // Get a hashed filename with the correct extension.
    public function hashName(string $path = ''): string {
        $this->hashName ??= SupportStr::random(40);

        $hash = $this->hashName.'.'.$this->extension();

        return $path !== '' ? $path.'/'.$hash : $hash;
    }

    // Process the image and return the raw bytes.
    public function toBytes(): string {
        if ($this->pipeline->hasChanges() && !$this->processed) {
            try {
                $this->contents = $this->resolveDriver()
                    ->process($this->value(), $this->pipeline);
            } catch (ImageException $e) {
                throw $e;
            } catch (\Exception $e) {
                throw new ImageException(
                    'Failed to process image: '.$e->getMessage(),
                    0,
                    $e,
                );
            }

            $this->pipeline = new ImagePipeline();
            $this->processed = true;
        }

        return $this->value();
    }

    // The contents, resolving the lazy loader.
    private function value(): string {
        $contents = $this->contents;

        return $contents is string ? $contents : $contents();
    }

    // Process the image and return as a base64 encoded string.
    public function toBase64(): string {
        return \base64_encode($this->toBytes());
    }

    // Process the image and return as a data URI.
    public function toDataUri(): string {
        return 'data:'.$this->mimeType().';base64,'.$this->toBase64();
    }

    // Get the file extension based on the MIME type.
    public function extension(): string {
        switch ($this->mimeType()) {
            case 'image/jpeg':
                return 'jpg';
            case 'image/png':
                return 'png';
            case 'image/gif':
                return 'gif';
            case 'image/webp':
                return 'webp';
            case 'image/avif':
            case 'image/x-avif':
                return 'avif';
            case 'image/heic':
            case 'image/x-heic':
            case 'image/heif':
                return 'heic';
            case 'image/jxl':
            case 'image/x-jxl':
                return 'jxl';
            case 'image/bmp':
                return 'bmp';
            case 'image/svg+xml':
                return 'svg';
            case 'image/tiff':
                return 'tiff';
            default:
                return 'bin';
        }
    }

    // Get the MIME type of the processed image.
    public function mimeType(): string {
        $this->cachedMimeType ??= ImageBytes::mimeType($this->toBytes());

        return $this->cachedMimeType;
    }

    // Get the dimensions of the processed image.
    public function dimensions(): (int, int) {
        $dimensions = $this->cachedDimensions;
        if ($dimensions is null) {
            $dimensions = $this->readDimensions();
            $this->cachedDimensions = $dimensions;
        }

        return $dimensions;
    }

    // Read the dimensions of the processed image.
    private function readDimensions(): (int, int) {
        $contents = $this->toBytes();

        // getimagesize() misreports HEIC's coded / padded frame size and
        // can't read JXL, so read them via the driver...
        if (
            C\contains(
                vec[
                    'image/heic',
                    'image/heif',
                    'image/x-heic',
                    'image/jxl',
                    'image/x-jxl',
                ],
                $this->mimeType(),
            )
        ) {
            try {
                return $this->resolveDriver()->dimensions($contents);
            } catch (\Throwable $_) {
                // The driver can't decode this image; fall back to the
                // native reader below...
            }
        }

        $size = ImageBytes::size($contents);

        if ($size is null) {
            throw new ImageException(
                'Unable to determine the dimensions of the image.',
            );
        }

        return tuple($size[0], $size[1]);
    }

    // Get the width of the processed image.
    public function width(): int {
        return $this->dimensions()[0];
    }

    // Get the height of the processed image.
    public function height(): int {
        return $this->dimensions()[1];
    }

    // Get the dominant (average) color of the image as a hex string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dominantColor(): string {
        $color = $this->cachedDominantColor;
        if ($color is null) {
            $contents = $this->value();

            if ($this->pipeline->hasChanges() && !$this->processed) {
                $contents = $this->resolveDriver()
                    ->process($contents, clone $this->pipeline);
            }

            $color = $this->resolveDriver()->dominantColor($contents);
            $this->cachedDominantColor = $color;
        }

        return $color;
    }

    // Set the driver to use for processing.
    public function using(string $driver): this {
        $clone = $this->newClone();

        $clone->driver = $driver;

        return $clone;
    }

    // Use the GD driver for processing.
    public function usingGd(): this {
        return $this->using('gd');
    }

    // Use the Imagick driver for processing.
    public function usingImagick(): this {
        return $this->using('imagick');
    }

    // Resolve the image processing driver.
    protected function resolveDriver(): Driver {
        return Container::getInstance()
            ->get<ImageManager>()
            ->driver($this->driver);
    }

    // Get the underlying uploaded file instance.
    public function file(): ?UploadedFile {
        return $this->file;
    }

    // Apply the callback when the value is truthy, returning its result,
    // or the default's, or the image.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function when(
        mixed $value,
        (function(Image, mixed): Image) $callback,
        ?(function(Image, mixed): Image) $default = null,
    ): Image {
        if (self::truthy($value)) {
            return $callback($this, $value);
        }

        return $default is nonnull ? $default($this, $value) : $this;
    }

    // Apply the callback when the value is falsy, returning its result, or
    // the default's, or the image.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function unless(
        mixed $value,
        (function(Image, mixed): Image) $callback,
        ?(function(Image, mixed): Image) $default = null,
    ): Image {
        if (!self::truthy($value)) {
            return $callback($this, $value);
        }

        return $default is nonnull ? $default($this, $value) : $this;
    }

    // Create an immutable clone with copied options.
    protected function newClone(): this {
        $clone = clone $this;

        $clone->pipeline = clone $this->pipeline;
        $clone->processed = false;
        $clone->cachedMimeType = null;
        $clone->cachedDimensions = null;
        $clone->cachedDominantColor = null;

        return $clone;
    }

    // Create an immutable clone with updated output options.
    protected function withOutput(
        (function(ImageOutputOptions): void) $callback,
    ): this {
        return $this->withClone($image ==> $callback($image->pipeline->output));
    }

    // Create an immutable clone with the given callback applied.
    protected function withClone((function(Image): void) $callback): this {
        $clone = $this->newClone();

        $callback($clone);

        return $clone;
    }

    // Create an HTTP response that represents the image.
    public function toResponse(mixed $request): Response {
        return new Response(
            $this->toBytes(),
            200,
            dict['Content-Type' => $this->mimeType()],
        );
    }

    // Prevent serialization of the image.
    public function __sleep(): vec<string> {
        throw new ImageException(
            'Images cannot be serialized. Store the image first and serialize the path instead.',
        );
    }

    // Get the string representation of the image.
    public function toString(): string {
        return $this->toDataUri();
    }

    // Get the string representation of the image.
    public function __toString(): string {
        return $this->toString();
    }

    // The size clamped to at least one pixel.
    private static function atLeastOne(int $value): int {
        return $value < 1 ? 1 : $value;
    }

    // The amount clamped to 0 through 100.
    private static function percent(int $value): int {
        return $value < 0 ? 0 : ($value > 100 ? 100 : $value);
    }

    // PHP truthiness, as Laravel's Conditionable reads its value.
    private static function truthy(mixed $value): bool {
        if ($value is null || $value === false || $value === 0) {
            return false;
        }
        if ($value === 0.0 || $value === '' || $value === '0') {
            return false;
        }

        return !(
            ($value is vec<_> || $value is dict<_, _>) && C\is_empty($value)
        );
    }
}
