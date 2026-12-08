namespace HackCompat\Image\Gd;

use namespace HH\Lib\C;
use type HackCompat\Image\{EditableImage, ImageBytes, ImageDecoder};

// Decodes images with GD. HHVM's bundled GD reads JPEG, PNG and GIF.
final class GdDecoder implements ImageDecoder {
    // The types HHVM's bundled GD reads.
    const vec<string> READABLE = vec['image/jpeg', 'image/png', 'image/gif'];

    public function decode(string $contents): EditableImage {
        $mediaType = ImageBytes::mimeType($contents);
        $native = C\contains(self::READABLE, $mediaType)
            ? \imagecreatefromstring($contents)
            : null;

        if (!($native is resource)) {
            throw new \Illuminate\Image\ImageException(
                'The GD driver cannot decode ['.$mediaType.'] images.',
            );
        }

        $image = GdImage::fromNative($native, $mediaType);

        return $mediaType === 'image/jpeg'
            ? $image->withOrientation(ImageBytes::jpegOrientation($contents))
            : $image;
    }
}
