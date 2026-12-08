namespace Illuminate\Image\Transformations;

use type Illuminate\Contracts\Image\Transformation;

// Laravel's Illuminate\Image\Transformations\Contain. A background of
// "dominant" fills with the image's dominant color.
final class Contain implements Transformation {
    public function __construct(
        public int $width,
        public int $height,
        public ?string $background = null,
    ) {}
}
