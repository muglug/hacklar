namespace Illuminate\Database\Eloquent;

/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class InvalidCastException extends \RuntimeException {
    public string $model;

    public function __construct(
        nonnull $model,
        public string $column,
        public string $castType,
    ) {
        $class = \get_class($model);
        parent::__construct(
            'Call to undefined cast ['.
            $castType.
            '] on column ['.
            $column.
            '] in model ['.
            $class.
            '].',
        );
        $this->model = $class;
    }
}
