namespace Illuminate\Image\Transformations;

use type Illuminate\Contracts\Image\Transformation;

// Laravel's Illuminate\Image\Transformations\Crop.
final class Crop implements Transformation {
    public function __construct(
        public int $width,
        public int $height,
        public int $x = 0,
        public int $y = 0,
    ) {}
}
