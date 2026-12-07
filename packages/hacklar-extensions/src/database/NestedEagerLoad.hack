namespace Hacklar;

use namespace HH\Lib\C;

final class NestedEagerLoad<TModel, TRelated>
    implements EagerLoad<TModel>, ProjectedEagerLoad {
    public function __construct(
        private NamedRelation<TModel> $relation,
        private vec<EagerLoad<TRelated>> $nested,
        private (function(TModel): vec<TRelated>) $relatedModels,
    ) {}

    public function name(): string {
        return $this->relation->name();
    }

    public function hasEagerLoadProjection(): bool {
        $relation = $this->relation;
        return $relation is ProjectedEagerLoad &&
            $relation->hasEagerLoadProjection();
    }

    public async function eagerLoad(
        Executor $db,
        vec<TModel> $models,
        EagerLoadState $state,
    ): Awaitable<void> {
        await $this->relation->eagerLoad($db, $models, $state);
        $related = vec[];
        foreach ($models as $model)
            foreach (($this->relatedModels)($model) as $item)
                $related[] = $item;
        if (C\is_empty($related)) return;
        await $state->loadSelections($db, $related, $this->nested);
    }
}
