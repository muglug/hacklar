namespace Illuminate\Database\Eloquent;

final class MissingAttributeException extends \OutOfBoundsException {
    public function __construct(nonnull $model, string $key) {
        parent::__construct(
            'The attribute ['.
            $key.
            '] either does not exist or was not retrieved for model ['.
            \get_class($model).
            '].',
        );
    }
}
