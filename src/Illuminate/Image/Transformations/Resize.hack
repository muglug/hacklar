namespace Illuminate\Image\Transformations;

use type Illuminate\Contracts\Image\Transformation;

// Laravel's Illuminate\Image\Transformations\Resize.
final class Resize implements Transformation {
    public function __construct(public ?int $width, public ?int $height) {}
}
