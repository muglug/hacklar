namespace Illuminate\Database\Eloquent\Factories;

use type HackCompat\Database\EloquentModel;
use type Hacklar\AggregateRelationLabel;

/**
 * Laravel's factory Relationship for has(): creates the related models for
 * a parent. The relation is the parent's typed has-one or has-many label;
 * the child's foreign key is set from the label's keys, where Laravel calls
 * the relationship method by name. Morph relations are left out, since
 * their type column lives in the label's query.
 */
final class Relationship<
    TParent as EloquentModel,
    TRelatedFields,
    TChild as EloquentModel,
    TChildRelations,
    TResult,
> {
    public function __construct(
        protected Factory<TChild> $factory,
        // The label resolved on the model it is used for.
        protected (function(TParent): AggregateRelationLabel<
            TParent,
            TRelatedFields,
            TChild,
            TChildRelations,
            TResult,
        >) $relationship,
    ) {}

    public async function createFor(TParent $parent): Awaitable<void> {
        $relationship = ($this->relationship)($parent);
        $join = $relationship->getJoin();
        $parentKey =
            $parent->getAttributeByName($relationship->getParentKeyName());
        if ($join is null) {
            await $this->factory
                ->set($relationship->getRelatedKeyName(), $parentKey)
                ->create(dict[], $parent);
            return;
        }
        // A belongs-to-many label: create the related models, then attach.
        $related = await $this->factory->create(dict[], $parent);
        await BelongsToManyRelationship::attach(
            $parent,
            $parentKey,
            $join,
            $relationship->getRelatedKeyName(),
            vec($related),
            dict[],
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
