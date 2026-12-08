namespace Illuminate\Database\Eloquent;

final class InvalidCastException extends \RuntimeException {
    public string $model;

    public function __construct(
        nonnull $model,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        public string $column,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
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
