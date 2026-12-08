namespace HackCompat\Image\Gd;

use namespace HH\Lib\Math;
use type HackCompat\Image\{Color, Direction, EditableImage, Geometry};
use type Illuminate\Image\ImageException;

// An image held as a GD true-color resource with an alpha channel.
final class GdImage implements EditableImage {
    // GD's IMG_FILTER_* and IMG_FLIP_* values, which have no Hack
    // declarations.
    const int FILTER_GRAYSCALE = 1;
    const int FILTER_GAUSSIAN_BLUR = 7;
    const int FLIP_HORIZONTAL = 1;
    const int FLIP_VERTICAL = 2;

    // The EXIF orientation of the decoded bytes, which orient() applies.
    private int $orientation = 1;

    private function __construct(
        private resource $native,
        private string $mediaType,
    ) {}

    // A true-color copy of a decoded GD image (palette images included).
    public static function fromNative(
        resource $source,
        string $mediaType,
    ): GdImage {
        $width = \imagesx($source) as int;
        $height = \imagesy($source) as int;
        $canvas = self::canvas($width, $height);
        \imagecopy($canvas, $source, 0, 0, 0, 0, $width, $height);
        \imagedestroy($source);

        return new GdImage($canvas, $mediaType);
    }

    // The image, recording the EXIF orientation for orient().
    public function withOrientation(int $orientation): this {
        $this->orientation = $orientation;

        return $this;
    }

    public function width(): int {
        return \imagesx($this->native) as int;
    }

    public function height(): int {
        return \imagesy($this->native) as int;
    }

    public function mediaType(): string {
        return $this->mediaType;
    }

    public function orient(): this {
        switch ($this->orientation) {
            case 2:
                $this->flip(Direction::HORIZONTAL);
                break;
            case 3:
                $this->rotate(180.0);
                break;
            case 4:
                $this->flip(Direction::VERTICAL);
                break;
            case 5:
                $this->rotate(90.0)->flip(Direction::HORIZONTAL);
                break;
            case 6:
                $this->rotate(90.0);
                break;
            case 7:
                $this->rotate(270.0)->flip(Direction::HORIZONTAL);
                break;
            case 8:
                $this->rotate(270.0);
                break;
            default:
                break;
        }
        $this->orientation = 1;

        return $this;
    }

    public function cover(int $width, int $height): this {
        list($x, $y, $cropWidth, $cropHeight) =
            Geometry::cover($this->width(), $this->height(), $width, $height);

        $canvas = self::canvas($width, $height);
        \imagecopyresampled(
            $canvas,
            $this->native,
            0,
            0,
            $x,
            $y,
            $width,
            $height,
            $cropWidth,
            $cropHeight,
        );

        return $this->replace($canvas);
    }

    public function contain(
        int $width,
        int $height,
        ?string $background = null,
    ): this {
        list($fitWidth, $fitHeight) = Geometry::fit(
            $this->width(),
            $this->height(),
            $width,
            $height,
            true,
        );

        $canvas = self::canvas($width, $height);
        \imagefilledrectangle(
            $canvas,
            0,
            0,
            $width - 1,
            $height - 1,
            self::allocate($canvas, $background ?? 'ffffff'),
        );
        \imagealphablending($canvas, true);
        \imagecopyresampled(
            $canvas,
            $this->native,
            Math\int_div($width - $fitWidth, 2),
            Math\int_div($height - $fitHeight, 2),
            0,
            0,
            $fitWidth,
            $fitHeight,
            $this->width(),
            $this->height(),
        );
        \imagealphablending($canvas, false);

        return $this->replace($canvas);
    }

    public function crop(
        int $width,
        int $height,
        int $x = 0,
        int $y = 0,
    ): this {
        $canvas = self::canvas($width, $height);
        \imagecopy(
            $canvas,
            $this->native,
            Math\maxva(0, -$x),
            Math\maxva(0, -$y),
            Math\maxva(0, $x),
            Math\maxva(0, $y),
            $width,
            $height,
        );

        return $this->replace($canvas);
    }

    public function resize(?int $width = null, ?int $height = null): this {
        return $this->resample(
            $width ?? $this->width(),
            $height ?? $this->height(),
        );
    }

    public function scaleDown(?int $width = null, ?int $height = null): this {
        list($width, $height) = Geometry::fit(
            $this->width(),
            $this->height(),
            $width,
            $height,
            false,
        );

        return $this->resample($width, $height);
    }

    public function rotate(float $angle, ?string $background = null): this {
        $angle = \fmod($angle, 360.0);
        if ($angle === 0.0) {
            return $this;
        }

        // GD turns counterclockwise.
        $rotated = \imagerotate(
            $this->native,
            -$angle,
            self::allocate($this->native, $background ?? 'ffffff'),
        );
        if (!($rotated is resource)) {
            throw new ImageException('The image could not be rotated.');
        }
        \imagealphablending($rotated, false);
        \imagesavealpha($rotated, true);

        return $this->replace($rotated);
    }

    public function blur(int $amount = 5): this {
        for ($i = 0; $i < $amount; $i++) {
            \imagefilter($this->native, self::FILTER_GAUSSIAN_BLUR);
        }

        return $this;
    }

    public function grayscale(): this {
        \imagefilter($this->native, self::FILTER_GRAYSCALE);

        return $this;
    }

    // Intervention Image's GD sharpen kernel.
    public function sharpen(int $amount = 10): this {
        $min = $amount >= 10 ? $amount * -0.01 : 0.0;
        $max = $amount * -0.025;
        $center = ((4 * $min + 4 * $max) * -1) + 1;

        \imageconvolution(
            $this->native,
            vec[
                vec[$min, $max, $min],
                vec[$max, $center, $max],
                vec[$min, $max, $min],
            ],
            1.0,
            0.0,
        );

        return $this;
    }

    public function flip(Direction $direction = Direction::VERTICAL): this {
        \imageflip(
            $this->native,
            $direction === Direction::VERTICAL
                ? self::FLIP_VERTICAL
                : self::FLIP_HORIZONTAL,
        );

        return $this;
    }

    public function colorAt(int $x, int $y): string {
        $color = \imagecolorat($this->native, $x, $y) as int;

        return Color::hex(
            ($color >> 16) & 0xFF,
            ($color >> 8) & 0xFF,
            $color & 0xFF,
        );
    }

    public function encode(string $format, int $quality): string {
        \ob_start();
        try {
            switch ($format) {
                case 'jpg':
                case 'jpeg':
                    // JPEG has no alpha, so flatten the image onto white.
                    $flat = \imagecreatetruecolor(
                        $this->width(),
                        $this->height(),
                    ) as resource;
                    \imagefill(
                        $flat,
                        0,
                        0,
                        \imagecolorallocate($flat, 255, 255, 255) as int,
                    );
                    \imagecopy(
                        $flat,
                        $this->native,
                        0,
                        0,
                        0,
                        0,
                        $this->width(),
                        $this->height(),
                    );
                    \imagejpeg($flat, '', $quality);
                    \imagedestroy($flat);
                    break;
                case 'png':
                    \imagepng($this->native);
                    break;
                case 'gif':
                    \imagegif($this->native);
                    break;
                default:
                    throw new ImageException(
                        'The GD driver cannot encode ['.$format.'] images.',
                    );
            }
        } finally {
            $bytes = \ob_get_clean();
        }

        return $bytes is string ? $bytes : '';
    }

    public function copy(): EditableImage {
        $canvas = self::canvas($this->width(), $this->height());
        \imagecopy(
            $canvas,
            $this->native,
            0,
            0,
            0,
            0,
            $this->width(),
            $this->height(),
        );

        return (new GdImage($canvas, $this->mediaType))
            ->withOrientation($this->orientation);
    }

    // Resample the whole image to the size.
    private function resample(int $width, int $height): this {
        if ($width === $this->width() && $height === $this->height()) {
            return $this;
        }

        $canvas = self::canvas($width, $height);
        \imagecopyresampled(
            $canvas,
            $this->native,
            0,
            0,
            0,
            0,
            $width,
            $height,
            $this->width(),
            $this->height(),
        );

        return $this->replace($canvas);
    }

    // Swap in a new resource, freeing the old one.
    private function replace(resource $native): this {
        \imagedestroy($this->native);
        $this->native = $native;

        return $this;
    }

    // A transparent true-color canvas that keeps its alpha channel.
    private static function canvas(int $width, int $height): resource {
        $canvas = \imagecreatetruecolor(
            Math\maxva(1, $width),
            Math\maxva(1, $height),
        ) as resource;
        \imagealphablending($canvas, false);
        \imagesavealpha($canvas, true);
        \imagefilledrectangle(
            $canvas,
            0,
            0,
            $width - 1,
            $height - 1,
            \imagecolorallocatealpha($canvas, 0, 0, 0, 127) as int,
        );

        return $canvas;
    }

    // Allocate the named color, with GD's alpha (0 opaque to 127 clear).
    private static function allocate(resource $image, string $color): int {
        $rgba = Color::parse($color);

        return \imagecolorallocatealpha(
            $image,
            $rgba['red'],
            $rgba['green'],
            $rgba['blue'],
            (int)Math\round((1.0 - $rgba['alpha']) * 127),
        ) as int;
    }
}
