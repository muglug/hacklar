namespace Illuminate\Database;

final class LazyLoadingViolationException extends \RuntimeException {
    public string $model;

    public function __construct(nonnull $model, public string $relation) {
        $class = \get_class($model);
        parent::__construct(
            'Attempted to lazy load ['.
            $relation.
            '] on model ['.
            $class.
            '] but lazy loading is disabled.',
        );
        $this->model = $class;
    }
}
