namespace HackCompat\Image;

use namespace HH\Lib\Math;

// The size calculations the image backends share.
final abstract class Geometry {
    // The size that fits within the box keeping the aspect ratio. A null
    // side follows from the other; without $upscale the size never grows.
    public static function fit(
        int $width,
        int $height,
        ?int $maxWidth,
        ?int $maxHeight,
        bool $upscale,
    ): (int, int) {
        $ratios = vec[];
        if ($maxWidth is nonnull) {
            $ratios[] = $maxWidth / $width;
        }
        if ($maxHeight is nonnull) {
            $ratios[] = $maxHeight / $height;
        }
        $ratio = Math\min($ratios) ?? 1.0;
        if (!$upscale && $ratio > 1) {
            $ratio = 1.0;
        }

        return tuple(
            Math\maxva(1, (int)Math\round($width * $ratio)),
            Math\maxva(1, (int)Math\round($height * $ratio)),
        );
    }

    // The centered region of the image that, scaled, exactly covers the
    // target size: (x, y, width, height).
    public static function cover(
        int $width,
        int $height,
        int $targetWidth,
        int $targetHeight,
    ): (int, int, int, int) {
        $ratio = Math\maxva($targetWidth / $width, $targetHeight / $height);
        $cropWidth = Math\minva(
            $width,
            Math\maxva(1, (int)Math\round($targetWidth / $ratio)),
        );
        $cropHeight = Math\minva(
            $height,
            Math\maxva(1, (int)Math\round($targetHeight / $ratio)),
        );

        return tuple(
            Math\int_div($width - $cropWidth, 2),
            Math\int_div($height - $cropHeight, 2),
            $cropWidth,
            $cropHeight,
        );
    }
}
