namespace Illuminate\Database\Eloquent;

/**
 * Laravel's HasBuilder narrows the builder type of a model's query
 * methods for static analysis; its methods only call the parent. Generated
 * models already return their typed query class (XQuery, or the class in
 * the model's "builder" option, with the UseEloquentBuilder attribute), so
 * the trait has nothing to add and is kept for models that name it.
 */
/* HAKANA_IGNORE[UnusedTrait] Laravel API. */
trait HasBuilder {}
