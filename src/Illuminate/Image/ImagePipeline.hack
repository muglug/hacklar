namespace Illuminate\Image;

use namespace HH\Lib\C;
use type Illuminate\Contracts\Image\Transformation;

// Laravel's Illuminate\Image\ImagePipeline. Hack has no object default
// parameters, so a null output means new options.
final class ImagePipeline {
    // The ordered image transformations.
    public vec<Transformation> $transformations = vec[];

    // The output options.
    public ImageOutputOptions $output;

    // Create a new image pipeline instance.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function __construct(?ImageOutputOptions $output = null) {
        $this->output = $output ?? new ImageOutputOptions();
    }

    // Add a transformation to the pipeline.
    public function add(Transformation $transformation): void {
        $this->transformations[] = $transformation;
    }

    // Determine if the pipeline has transformations or output changes.
    public function hasChanges(): bool {
        return
            !C\is_empty($this->transformations) || $this->output->hasChanges();
    }

    // Clone the output options with the pipeline.
    public function __clone(): void {
        $this->output = clone $this->output;
    }
}
