namespace Illuminate\Database\Eloquent;

final class RelationNotFoundException extends \RuntimeException {
    public string $model = '';
    public string $relation = '';

    public static function make(
        nonnull $model,
        string $relation,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $type = null,
    ): RelationNotFoundException {
        $class = \get_class($model);
        $instance = new RelationNotFoundException(
            $type is null
                ? 'Call to undefined relationship ['.
                $relation.
                '] on model ['.
                $class.
                '].'
                : 'Call to undefined relationship ['.
                $relation.
                '] on model ['.
                $class.
                '] of type ['.
                $type.
                '].',
        );
        $instance->model = $class;
        $instance->relation = $relation;
        return $instance;
    }
}
