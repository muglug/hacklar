namespace HackCompat\Image\Imagick;

use namespace HH\Lib\{C, Math, Str};
use type HackCompat\Image\{Color, Direction, EditableImage, Geometry};
use type Illuminate\Image\ImageException;

// An image held as an Imagick wand.
final class ImagickImage implements EditableImage {
    public function __construct(
        private \Imagick $native,
        private string $mediaType,
    ) {}

    public function width(): int {
        return $this->native->getImageWidth();
    }

    public function height(): int {
        return $this->native->getImageHeight();
    }

    public function mediaType(): string {
        return $this->mediaType;
    }

    public function orient(): this {
        switch ($this->native->getImageOrientation()) {
            case \Imagick::ORIENTATION_TOPRIGHT:
                $this->native->flopImage();
                break;
            case \Imagick::ORIENTATION_BOTTOMRIGHT:
                $this->native->rotateImage(new \ImagickPixel('none'), 180.0);
                break;
            case \Imagick::ORIENTATION_BOTTOMLEFT:
                $this->native->flipImage();
                break;
            case \Imagick::ORIENTATION_LEFTTOP:
                $this->native->transposeImage();
                break;
            case \Imagick::ORIENTATION_RIGHTTOP:
                $this->native->rotateImage(new \ImagickPixel('none'), 90.0);
                break;
            case \Imagick::ORIENTATION_RIGHTBOTTOM:
                $this->native->transverseImage();
                break;
            case \Imagick::ORIENTATION_LEFTBOTTOM:
                $this->native->rotateImage(new \ImagickPixel('none'), 270.0);
                break;
            default:
                return $this;
        }
        $this->native->setImageOrientation(\Imagick::ORIENTATION_TOPLEFT);
        $this->native->setImagePage(0, 0, 0, 0);

        return $this;
    }

    public function cover(int $width, int $height): this {
        list($x, $y, $cropWidth, $cropHeight) =
            Geometry::cover($this->width(), $this->height(), $width, $height);

        $this->native->cropImage($cropWidth, $cropHeight, $x, $y);
        $this->native->setImagePage(0, 0, 0, 0);

        return $this->resample($width, $height);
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
        $this->resample($fitWidth, $fitHeight);

        return $this->place(
            $width,
            $height,
            Math\int_div($width - $fitWidth, 2),
            Math\int_div($height - $fitHeight, 2),
            $background ?? 'ffffff',
        );
    }

    public function crop(
        int $width,
        int $height,
        int $x = 0,
        int $y = 0,
    ): this {
        return $this->place($width, $height, -$x, -$y, 'transparent');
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

        // Imagick turns clockwise.
        $this->native
            ->rotateImage(self::pixel($background ?? 'ffffff'), $angle);
        $this->native->setImagePage(0, 0, 0, 0);

        return $this;
    }

    // Intervention Image's Imagick blur.
    public function blur(int $amount = 5): this {
        $this->native->blurImage(1.0 * $amount, 0.5 * $amount);

        return $this;
    }

    public function grayscale(): this {
        $this->native->modulateImage(100.0, 0.0, 100.0);

        return $this;
    }

    // Intervention Image's Imagick sharpen.
    public function sharpen(int $amount = 10): this {
        $this->native->unsharpMaskImage(1.0, 1.0, $amount / 6.25, 0.0);

        return $this;
    }

    public function flip(Direction $direction = Direction::VERTICAL): this {
        if ($direction === Direction::VERTICAL) {
            $this->native->flipImage();
        } else {
            $this->native->flopImage();
        }

        return $this;
    }

    public function colorAt(int $x, int $y): string {
        $color = $this->native->getImagePixelColor($x, $y)->getColor();

        return Color::hex(
            (int)($color['r'] ?? 0),
            (int)($color['g'] ?? 0),
            (int)($color['b'] ?? 0),
        );
    }

    public function encode(string $format, int $quality): string {
        $name = self::FORMATS[$format] ?? null;
        if ($name is null || C\is_empty(\Imagick::queryFormats($name))) {
            throw new ImageException(
                'The Imagick driver cannot encode ['.$format.'] images.',
            );
        }

        $image = clone $this->native;
        if ($name === 'JPEG') {
            // JPEG has no alpha, so flatten the image onto white.
            $image->setImageBackgroundColor(new \ImagickPixel('white'));
            $image = $image->mergeImageLayers(\Imagick::LAYERMETHOD_FLATTEN);
        }

        $image->setImageFormat($name);
        $image->setImageCompressionQuality($quality);
        $image->stripImage();

        try {
            $bytes = $image->getImageBlob();
        } catch (\ImagickException $e) {
            throw new ImageException(
                'The Imagick driver cannot encode ['.$format.'] images.',
                0,
                $e,
            );
        } finally {
            $image->clear();
        }

        // Builds with a decode delegate but no encoder return no bytes.
        if ($bytes === '') {
            throw new ImageException(
                'The Imagick driver cannot encode ['.$format.'] images.',
            );
        }

        return $bytes;
    }

    public function copy(): EditableImage {
        return new ImagickImage(clone $this->native, $this->mediaType);
    }

    // The Imagick format names of the output formats.
    const dict<string, string> FORMATS = dict[
        'jpg' => 'JPEG',
        'jpeg' => 'JPEG',
        'png' => 'PNG',
        'gif' => 'GIF',
        'webp' => 'WEBP',
        'avif' => 'AVIF',
        'heic' => 'HEIC',
        'jxl' => 'JXL',
        'bmp' => 'BMP',
    ];

    // Resample the whole image to the size.
    private function resample(int $width, int $height): this {
        if ($width !== $this->width() || $height !== $this->height()) {
            $this->native->resizeImage(
                Math\maxva(1, $width),
                Math\maxva(1, $height),
                \Imagick::FILTER_TRIANGLE,
                1.0,
            );
        }

        return $this;
    }

    // Put the image at the offset on a canvas of the size filled with the
    // color.
    private function place(
        int $width,
        int $height,
        int $x,
        int $y,
        string $background,
    ): this {
        $canvas = new \Imagick();
        $canvas->newImage(
            Math\maxva(1, $width),
            Math\maxva(1, $height),
            self::pixel($background),
        );
        $canvas->setImageFormat($this->native->getImageFormat());
        $canvas->compositeImage(
            $this->native,
            \Imagick::COMPOSITE_OVER,
            $x,
            $y,
        );
        $this->native->clear();
        $this->native = $canvas;

        return $this;
    }

    // An ImagickPixel for the named color.
    private static function pixel(string $color): \ImagickPixel {
        $rgba = Color::parse($color);

        return new \ImagickPixel(Str\format(
            'rgba(%d,%d,%d,%s)',
            $rgba['red'],
            $rgba['green'],
            $rgba['blue'],
            (string)$rgba['alpha'],
        ));
    }
}
