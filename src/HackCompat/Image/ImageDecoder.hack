namespace HackCompat\Image;

// Decodes image bytes for one backend, standing in for Intervention
// Image's ImageManager, which Laravel's GD and Imagick drivers create.
interface ImageDecoder {
    // Decode the bytes into an editable image.
    public function decode(string $contents): EditableImage;
}
