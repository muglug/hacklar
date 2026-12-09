namespace Illuminate\Database\Eloquent;

use type HackCompat\Database\EloquentModel;
use type Hacklar\{AggregateRelationLabel, Column};

/**
 * Laravel's PendingHasThroughRelationship, from Model::through(): has()
 * builds the has-many-through relation from the local relation and the
 * intermediate model's distant relation.
 *
 * Hack differences:
 * - Both relations are typed has-one or has-many labels of the models'
 *   relations enums, where Laravel
 *   takes relationship names or callbacks; the magic hasX() methods are
 *   left out.
 * - has() always returns a HasManyThrough, since its type cannot depend
 *   on the relations; call one() on it for Laravel's HasOneThrough.
 * - A morph local relation's type constraint lives in the label's
 *   query, so its where clauses constrain the intermediate rows.
 */
final class PendingHasThroughRelationship<
    TRoot,
    TIntermediateFields,
    TIntermediate as EloquentModel,
    TIntermediateRelations,
    TLocalValue,
> {
    public function __construct(
        private EloquentModel $rootModel,
        private TRoot $root,
        private AggregateRelationLabel<
            TRoot,
            TIntermediateFields,
            TIntermediate,
            TIntermediateRelations,
            TLocalValue,
        > $localRelationship,
    ) {}

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function has<TFields, TRelated, TRelatedRelations, TValue>(
        \HH\EnumClass\Label<
            TIntermediateRelations,
            AggregateRelationLabel<
                TIntermediate,
                TFields,
                TRelated,
                TRelatedRelations,
                TValue,
            >,
        > $callback,
    ): Relations\HasManyThrough<
        TFields,
        TRelated,
        TRelatedRelations,
        TRoot,
        Builder<TFields, TRelated, TRelatedRelations>,
        arraykey,
    > {
        $db = $this->rootModel->getConnection();
        $intermediateQuery = $this->localRelationship->newRelatedQuery($db);
        $intermediate = $intermediateQuery->getModel();
        $callback = $intermediateQuery->relation($callback);
        $localKey = $this->localRelationship->getParentKeyName();
        $root = $this->rootModel;
        $secondKey = $callback->getRelatedKeyName();
        return new Relations\HasManyThrough<
            TFields,
            TRelated,
            TRelatedRelations,
            TRoot,
            Builder<TFields, TRelated, TRelatedRelations>,
            arraykey,
        >(
            $callback->newRelatedQuery($db),
            $this->root,
            $intermediate->getTable(),
            $this->localRelationship->getRelatedKeyName(),
            new Column<arraykey>($secondKey, $value ==> $value as arraykey),
            $localKey,
            $callback->getParentKeyName(),
            () ==> {
                $value = $root->getAttributes()[$localKey] ?? null;
                return $value is arraykey ? $value : null;
            },
            true,
            $intermediateQuery->getWhereCondition(),
        );
    }
}
