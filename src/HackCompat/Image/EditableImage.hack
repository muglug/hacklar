namespace HackCompat\Image;

// A decoded image the Illuminate\Image drivers edit, standing in for
// Intervention Image's ImageInterface, which Laravel's drivers wrap. Each
// edit changes the image in place and returns it.
interface EditableImage {
    // The width in pixels.
    public function width(): int;

    // The height in pixels.
    public function height(): int;

    // The MIME type of the bytes the image was decoded from.
    public function mediaType(): string;

    // Rotate and flip the image upright from its EXIF orientation.
    public function orient(): this;

    // Resize and crop the image from its center to exactly fill the size.
    public function cover(int $width, int $height): this;

    // Resize the image to fit within the size and pad the rest with the
    // background color (white by default).
    public function contain(
        int $width,
        int $height,
        ?string $background = null,
    ): this;

    // Cut out a region of the size at the offset; parts outside the image
    // are transparent.
    public function crop(int $width, int $height, int $x = 0, int $y = 0): this;

    // Resize to the size, ignoring the aspect ratio; a null side keeps its
    // current length.
    public function resize(?int $width = null, ?int $height = null): this;

    // Resize to fit within the size keeping the aspect ratio, never
    // enlarging; a null side follows from the other.
    public function scaleDown(?int $width = null, ?int $height = null): this;

    // Rotate clockwise by the angle, filling the uncovered corners with the
    // background color (white by default).
    public function rotate(float $angle, ?string $background = null): this;

    // Blur by the amount.
    public function blur(int $amount = 5): this;

    // Remove the colors.
    public function grayscale(): this;

    // Sharpen by the amount.
    public function sharpen(int $amount = 10): this;

    // Mirror the image top to bottom or left to right.
    public function flip(Direction $direction = Direction::VERTICAL): this;

    // The color of a pixel as "#rrggbb", ignoring its alpha.
    public function colorAt(int $x, int $y): string;

    // Encode the image as the format ("jpg", "png", "webp", ...) at the
    // quality, where the format has one.
    public function encode(string $format, int $quality): string;

    // An independent copy of the image.
    public function copy(): EditableImage;
}
