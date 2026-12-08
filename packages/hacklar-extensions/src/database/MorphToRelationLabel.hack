namespace Hacklar;

<<__Sealed(CountableMorphToRelationLabel::class)>>
class MorphToRelationLabel<TModel, TValue>
    extends RelationLabel<TModel, TValue> {
    public function __construct(
        string $name,
        (function(TModel): Awaitable<TValue>) $lazy,
        (function(Executor, vec<TModel>): Awaitable<vec<TValue>>) $eager,
        (function(TModel, RelationLabel<TModel, TValue>, TValue): void) $assign,
        (function(mixed): TValue) $decode,
        private (function(
            TModel,
            RelationLabel<TModel, TValue>,
        ): TValue) $cached,
    )[write_props] {
        parent::__construct($name, $lazy, $eager, $assign, $decode);
    }

    // The related models of one morph type, loading the relation on the
    // models that miss it first, each once: the targets Laravel's loadMorph and
    // loadMorphCount load relations and aggregates on.
    public async function morphTargets<TRelated>(
        Executor $db,
        vec<TModel> $models,
        (function(TValue): ?TRelated) $target,
    ): Awaitable<vec<TRelated>> {
        await (new EagerLoadState(true))->load($db, $this, $models);
        $related = dict[];
        foreach ($models as $model) {
            $item = $target(($this->cached)($model, $this));
            if ($item is nonnull)
                $related[\spl_object_hash($item) as string] = $item;
        }
        return vec($related);
    }

    public function morphWith<TRelated>(
        (function(TValue): ?TRelated) $target,
        EagerLoad<TRelated> ...$relations
    ): EagerLoad<TModel> {
        return new NestedEagerLoad(
            $this,
            $relations,
            $model ==> {
                $related = $target(($this->cached)($model, $this));
                return $related is null ? vec[] : vec[$related];
            },
        );
    }
}
