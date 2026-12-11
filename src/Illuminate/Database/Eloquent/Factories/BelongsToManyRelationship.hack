namespace Illuminate\Database\Eloquent\Factories;

use namespace HH\Lib\C;

use type HackCompat\Database\EloquentModel;
use type Hacklar\{AggregateRelationLabel, RelationAggregateJoin};

/**
 * Laravel's BelongsToManyRelationship for hasAttached(): creates the
 * related models (or takes the given ones) and inserts the pivot rows
 * named by the parent's typed belongs-to-many label, with the pivot
 * attributes or the callback's attributes for the parent.
 */
final class BelongsToManyRelationship<
    TParent as EloquentModel,
    TRelatedFields,
    TRelated as EloquentModel,
    TRelatedRelations,
    TResult,
> {
    public function __construct(
        protected Factory<TRelated> $factory,
        protected (function(TParent): dict<string, mixed>) $pivot,
        // The label resolved on the model it is used for.
        protected (function(TParent): AggregateRelationLabel<
            TParent,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >) $relationship,
        protected vec<TRelated> $models = vec[],
    ) {}

    public async function createFor(TParent $model): Awaitable<void> {
        $relationship = ($this->relationship)($model);
        $join = $relationship->getJoin();
        invariant(
            $join is nonnull,
            'hasAttached() needs a belongs-to-many relation',
        );
        $related = $this->models;
        if (C\is_empty($related))
            $related = vec(await $this->factory->create(dict[], $model));
        await self::attach(
            $model,
            $model->getAttributes()[$relationship->getParentKeyName()] ?? null,
            $join,
            $relationship->getRelatedKeyName(),
            $related,
            ($this->pivot)($model),
        );
    }

    // Inserts a pivot row for each related model.
    public static async function attach(
        EloquentModel $parent,
        mixed $parentKey,
        RelationAggregateJoin $join,
        string $relatedKey,
        vec<EloquentModel> $related,
        dict<string, mixed> $pivot,
    ): Awaitable<void> {
        $rows = vec[];
        foreach ($related as $item) {
            $row = dict[];
            foreach ($pivot as $column => $value)
                $row[$column] = \Hacklar\Value::scalar($value);
            $row[$join['local']] = \Hacklar\Value::scalar($parentKey);
            $row[$join['foreign']] = \Hacklar\Value::scalar(
                $item->getAttributes()[$relatedKey] ?? null,
            );
            $discriminator = $join['discriminator'] ?? null;
            if ($discriminator is nonnull)
                $row[$discriminator[0]] = $discriminator[1];
            $rows[] = $row;
        }
        foreach ($rows as $row)
            await \Hacklar\Writes::insert(
                $parent->getConnection(),
                $join['table'],
                vec[$row],
            );
    }

    public function recycle(
        Recycled $recycle,
        ?\Hacklar\Executor $executor = null,
    ): this {
        $relationship = clone $this;
        $relationship->factory =
            $this->factory->recycle($recycle)->onExecutor($executor);
        return $relationship;
    }
}
