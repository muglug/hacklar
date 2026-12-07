namespace Hacklar;

<<__Sealed(AggregateRelationLabel::class)>>
class RelatedRelationLabel<TModel, TRelated, TValue>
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
        ): vec<TRelated>) $cachedModels,
    )[write_props] {
        parent::__construct($name, $lazy, $eager, $assign, $decode);
    }

    public function with(EagerLoad<TRelated> ...$relations): EagerLoad<TModel> {
        return new NestedEagerLoad(
            $this,
            $relations,
            $model ==> $this->relatedModels($model),
        );
    }

    public function relatedModels(TModel $model): vec<TRelated> {
        return ($this->cachedModels)($model, $this);
    }
}
