namespace Illuminate\Database\Eloquent;

use type HackCompat\Database\EloquentModel;
use type Hacklar\{AggregateRelationLabel, Column};

/**
 * Laravel's PendingHasThroughRelationship, from Model::through(): has()
 * builds the has-many-through relation from the local relation and the
 * intermediate model's distant relation.
 *
 * Hack differences:
 * - Both relations are typed has-one or has-many labels, where Laravel
 *   takes relationship names or callbacks; the magic hasX() methods are
 *   left out.
 * - has() always returns a HasManyThrough, since its type cannot depend
 *   on the relations; call one() on it for Laravel's HasOneThrough.
 * - Morph local relations are left out: their type constraint lives in
 *   the label's query.
 */
final class PendingHasThroughRelationship<
    TRoot,
    TIntermediateFields,
    TIntermediate as EloquentModel,
    TLocalValue,
> {
    public function __construct(
        private EloquentModel $rootModel,
        private TRoot $root,
        private AggregateRelationLabel<
            TRoot,
            TIntermediateFields,
            TIntermediate,
            TLocalValue,
        > $localRelationship,
    ) {}

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function has<TFields, TRelated, TValue>(
        AggregateRelationLabel<TIntermediate, TFields, TRelated, TValue>
            $distantRelation,
    ): Relations\HasManyThrough<
        TFields,
        TRelated,
        TRoot,
        Builder<TFields, TRelated>,
        arraykey,
    > {
        $db = $this->rootModel->getConnection();
        $intermediate =
            $this->localRelationship->newRelatedQuery($db)->getModel();
        $localKey = $this->localRelationship->getParentKeyName();
        $root = $this->rootModel;
        $secondKey = $distantRelation->getRelatedKeyName();
        return new Relations\HasManyThrough<
            TFields,
            TRelated,
            TRoot,
            Builder<TFields, TRelated>,
            arraykey,
        >(
            $distantRelation->newRelatedQuery($db),
            $this->root,
            $intermediate->getTable(),
            $this->localRelationship->getRelatedKeyName(),
            new Column<arraykey>($secondKey, $value ==> $value as arraykey),
            $localKey,
            $distantRelation->getParentKeyName(),
            () ==> {
                $value = $root->getAttributes()[$localKey] ?? null;
                return $value is arraykey ? $value : null;
            },
        );
    }
}
