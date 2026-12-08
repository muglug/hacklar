namespace Illuminate\Image\Drivers;

use namespace HH\Lib\{C, Str};
use type HackCompat\Image\{Direction, EditableImage, ImageBytes, ImageDecoder};
use type Illuminate\Contracts\Image\{
    Driver,
    Transformation,
    TransformationHandler,
};
use type Illuminate\Image\{ImageException, ImageOutputOptions, ImagePipeline};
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

// Laravel's Illuminate\Image\Drivers\InterventionDriver. Laravel wraps the
// Intervention Image library; it is not available to Hack, so the
// HackCompat\Image layer stands in for it: createManager() returns an
// ImageDecoder over GD or Imagick, and handlers and edits work on its
// EditableImage. Handlers are looked up with is_a() where Laravel uses
// instanceof with a class string.
abstract class InterventionDriver implements Driver {
    // The registered transformation handlers.
    protected dict<classname<Transformation>, TransformationHandler>
        $transformationHandlers = dict[];

    // The image decoder, in place of Intervention's image manager.
    <<__LateInit>> protected ImageDecoder $manager;

    // Create a new Intervention driver instance.
    public function __construct() {
        $this->manager = $this->createManager();
    }

    // Create the underlying image decoder.
    abstract protected function createManager(): ImageDecoder;

    // Ensure the image extension the driver uses is loaded. Laravel checks
    // that Intervention Image is installed.
    abstract public function ensureRequirementsAreMet(): void;

    // Process the given image contents with the specified pipeline.
    public function process(string $contents, ImagePipeline $pipeline): string {
        $mimeType = ImageBytes::mimeType($contents);

        if (
            !C\contains(
                vec[
                    'image/jpeg',
                    'image/png',
                    'image/bmp',
                    'image/gif',
                    'image/webp',
                    'image/avif',
                    'image/x-avif',
                    'image/heic',
                    'image/x-heic',
                    'image/heif',
                    'image/jxl',
                    'image/x-jxl',
                ],
                $mimeType,
            )
        ) {
            throw new ImageException(
                'The image format ['.$mimeType.'] is not supported.',
            );
        }

        $image = $this->manager->decode($contents);

        foreach ($pipeline->transformations as $transformation) {
            $handler = $this->transformationHandlerFor($transformation);
            if ($handler is nonnull) {
                $image = $handler($image, $transformation);

                continue;
            }

            $image = $this->apply($image, $transformation);
        }

        $quality =
            $pipeline->output->quality ?? ImageOutputOptions::DEFAULT_QUALITY;

        $format = $pipeline->output->format;
        if ($format is nonnull) {
            return $image->encode($format, $quality);
        }

        return $image->encode(self::formatOf($image->mediaType()), $quality);
    }

    // Apply one built-in transformation.
    protected function apply(
        EditableImage $image,
        Transformation $transformation,
    ): EditableImage {
        if ($transformation is Orient) {
            return $image->orient();
        }
        if ($transformation is Cover) {
            return
                $image->cover($transformation->width, $transformation->height);
        }
        if ($transformation is Contain) {
            return $image->contain(
                $transformation->width,
                $transformation->height,
                $this->resolveBackground($image, $transformation->background),
            );
        }
        if ($transformation is Crop) {
            return $image->crop(
                $transformation->width,
                $transformation->height,
                $transformation->x,
                $transformation->y,
            );
        }
        if ($transformation is Resize) {
            return
                $image->resize($transformation->width, $transformation->height);
        }
        if ($transformation is Rotate) {
            return $image->rotate(
                $transformation->angle,
                $this->resolveBackground($image, $transformation->background),
            );
        }
        if ($transformation is Scale) {
            return $image->scaleDown(
                $transformation->width,
                $transformation->height,
            );
        }
        if ($transformation is Blur) {
            return $image->blur($transformation->amount);
        }
        if ($transformation is Grayscale) {
            return $image->grayscale();
        }
        if ($transformation is Sharpen) {
            return $image->sharpen($transformation->amount);
        }
        if ($transformation is FlipVertically) {
            return $image->flip(Direction::VERTICAL);
        }
        if ($transformation is FlipHorizontally) {
            return $image->flip(Direction::HORIZONTAL);
        }

        throw new ImageException(
            'The image transformation ['.
            \get_class($transformation).
            '] is not supported.',
        );
    }

    // The output format that keeps the decoded image's media type, as
    // Intervention's MediaTypeEncoder picks it.
    private static function formatOf(string $mediaType): string {
        switch ($mediaType) {
            case 'image/jpeg':
                return 'jpg';
            case 'image/gif':
            case 'image/x-gif':
                return 'gif';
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
            default:
                return Str\strip_prefix($mediaType, 'image/');
        }
    }

    // Get the dimensions of the given image contents.
    public function dimensions(string $contents): (int, int) {
        $image = $this->manager->decode($contents);

        return tuple($image->width(), $image->height());
    }

    // Resolve a background color, expanding the "dominant" sentinel when
    // needed.
    protected function resolveBackground(
        EditableImage $image,
        ?string $background,
    ): ?string {
        return $background === 'dominant'
            ? $this->dominantColorFrom($image)
            : $background;
    }

    // Get the dominant (average) color of the image as a hex string.
    public function dominantColor(string $contents): string {
        return $this->dominantColorFrom($this->manager->decode($contents));
    }

    // Sample the dominant color by resizing the image to a single pixel.
    protected function dominantColorFrom(EditableImage $image): string {
        return $image->copy()->resize(1, 1)->colorAt(0, 0);
    }

    // Register a transformation handler.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function transformUsing(
        classname<Transformation> $transformation,
        TransformationHandler $callback,
    ): this {
        $this->transformationHandlers[$transformation] = $callback;

        return $this;
    }

    // Get the handler for the given transformation.
    protected function transformationHandlerFor(
        Transformation $transformation,
    ): ?TransformationHandler {
        foreach ($this->transformationHandlers as $class => $handler) {
            if (
                \get_class($transformation) === $class ||
                \is_subclass_of($transformation, $class)
            ) {
                return $handler;
            }
        }

        return null;
    }
}
