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
