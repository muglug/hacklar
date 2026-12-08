namespace Illuminate\Image\Transformations;

use type Illuminate\Contracts\Image\Transformation;

// Laravel's Illuminate\Image\Transformations\Rotate. A background of
// "dominant" fills with the image's dominant color.
final class Rotate implements Transformation {
    public function __construct(
        public float $angle,
        public ?string $background = null,
    ) {}
}
