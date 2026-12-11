namespace HackCompat\Database;

/**
 * A model whose relations a generated enum class names. Laravel's
 * Collection, paginators and factories name relations by string; here they
 * take the models' relation labels, and a method-level where constraint on
 * this interface gives them the enum class when the class type parameter
 * is only an EloquentModel. Illuminate\Database\Eloquent\Model implements
 * it with its TRelations.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Bounds a model type by its relations enum in where constraints, which Model<_, _, _, _, _> cannot express. */
interface HasRelations<TRelations> {
    public static function relation<T>(
        \HH\EnumClass\Label<TRelations, T> $label,
    ): T;
}
