namespace Illuminate\Database\Eloquent\Relations;

use type Illuminate\Database\Eloquent\Model;

/**
 * The base class of generated pivot models. bin/models makes the model of
 * each table that a belongs_to_many relation uses as its pivot extend this
 * class, or MorphPivot for a polymorphic pivot.
 */
abstract class Pivot<TFields, TInsert, TUpdate, TModel>
    extends Model<TFields, TInsert, TUpdate, TModel> {
    use Concerns\AsPivot<TFields, TInsert, TUpdate, TModel>;

    protected bool $incrementing = false;
}
