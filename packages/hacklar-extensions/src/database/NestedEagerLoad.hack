namespace Hacklar;

use namespace HH\Lib\C;

final class NestedEagerLoad<TModel, TRelated, TValue>
    implements EagerLoad<TModel> {
    public function __construct(
        private RelatedRelationLabel<TModel, TRelated, TValue> $relation,
        private vec<EagerLoad<TRelated>> $nested,
    ) {}

    public function name(): string {
        return $this->relation->name();
    }

    public async function eagerLoad(
        Executor $db,
        vec<TModel> $models,
        EagerLoadState $state,
    ): Awaitable<void> {
        await $this->relation->eagerLoad($db, $models, $state);
        $related = vec[];
        foreach ($models as $model)
            foreach ($this->relation->relatedModels($model) as $item)
                $related[] = $item;
        if (C\is_empty($related)) return;
        foreach ($this->nested as $selection)
            await $selection->eagerLoad($db, $related, $state);
    }
}
