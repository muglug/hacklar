namespace Illuminate\Validation\Rules;

// Laravel's Illuminate\Validation\Rules\ImageFile, made by File::image() or
// Rule::imageFile().
final class ImageFile extends File {
    // Create a new image file rule instance.
    public function __construct(bool $allowSvg = false) {
        parent::__construct();

        if ($allowSvg) {
            $this->rules('image:allow_svg');
        } else {
            $this->rules('image');
        }
    }

    // The dimension constraints for the uploaded file.
    public function dimensions(Dimensions $dimensions): this {
        $this->rules($dimensions);

        return $this;
    }
}
