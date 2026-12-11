namespace HackCompat\Database;

/**
 * The relation a label names on a model, as $model::relation($label).
 * Collection, Factory and the morph loaders call it on a model whose
 * HasRelations bound comes from a method-level where constraint or a
 * method type parameter: Hakana resolves a static call on such a value
 * to the class-level bound (EloquentModel), or to Model's own TRelations
 * when the bound is a Model, while this parameter type gives it the
 * label's enum class. hh accepts the direct call.
 */
function relation_of<TRelations, T>(
    HasRelations<TRelations> $model,
    \HH\EnumClass\Label<TRelations, T> $label,
): T {
    return $model::relation($label);
}
