namespace HackCompat\Image\Imagick;

use type HackCompat\Image\{EditableImage, ImageBytes, ImageDecoder};

// Decodes images with Imagick. An animated image keeps its first frame.
final class ImagickDecoder implements ImageDecoder {
    public function decode(string $contents): EditableImage {
        $mediaType = ImageBytes::mimeType($contents);
        $native = new \Imagick();

        try {
            $native->readImageBlob($contents);
        } catch (\ImagickException $e) {
            throw new \Illuminate\Image\ImageException(
                'The Imagick driver cannot decode ['.$mediaType.'] images.',
                0,
                $e,
            );
        }

        if ($native->getNumberImages() > 1) {
            $native->setIteratorIndex(0);
            $native = $native->getImage();
        }

        return new ImagickImage($native, $mediaType);
    }
}
