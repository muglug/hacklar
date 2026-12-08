namespace Illuminate\Contracts\Image;

use type HackCompat\Image\EditableImage;
use type Illuminate\Image\ImagePipeline;

// A custom transformation handler: given the decoded image and the
// transformation, it returns the edited image.
type TransformationHandler = (function(
    EditableImage,
    Transformation,
): EditableImage);

// Laravel's Illuminate\Contracts\Image\Driver. Handlers receive the Hack
// EditableImage where Laravel passes an Intervention ImageInterface, and
// dimensions() returns a (width, height) tuple.
interface Driver {
    // Process the given image contents with the specified pipeline.
    public function process(string $contents, ImagePipeline $pipeline): string;

    // Get the dimensions of the given image contents.
    public function dimensions(string $contents): (int, int);

    // Get the dominant (average) color of the image as a hex string.
    public function dominantColor(string $contents): string;

    // Register a transformation handler.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function transformUsing(
        classname<Transformation> $transformation,
        TransformationHandler $callback,
    ): this;
}
