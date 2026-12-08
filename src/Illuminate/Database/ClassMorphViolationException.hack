namespace Illuminate\Database;

// Laravel takes the model or its class name; a class name is taken here.
final class ClassMorphViolationException extends \RuntimeException {
    public string $model;

    public function __construct(string $model) {
        parent::__construct('No morph map defined for model ['.$model.'].');
        $this->model = $model;
    }
}
