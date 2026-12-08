namespace Illuminate\Image\Transformations;

use type Illuminate\Contracts\Image\Transformation;

// Laravel's Illuminate\Image\Transformations\Sharpen.
final class Sharpen implements Transformation {
    public function __construct(public int $amount) {}
}
