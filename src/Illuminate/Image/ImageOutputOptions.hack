namespace Illuminate\Image;

// Laravel's Illuminate\Image\ImageOutputOptions.
final class ImageOutputOptions {
    // The default output quality.
    const int DEFAULT_QUALITY = 70;

    // The output format: webp, jpg, jpeg, png, gif, avif, heic, jxl or bmp.
    public ?string $format = null;

    // The output quality (1-100).
    public ?int $quality = null;

    // Determine if any output options have been set.
    public function hasChanges(): bool {
        return $this->format is nonnull || $this->quality is nonnull;
    }
}
