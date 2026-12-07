namespace Hacklar;

use namespace HH\Lib\Vec;

final class ConstrainedMorphToRelationLabel<
    TModel,
    TValue,
    TCounts,
    TConstraints,
> extends CountableMorphToRelationLabel<TModel, TValue, TCounts> {
    private vec<TConstraints> $constraints = vec[];

    public function __construct(
        string $name,
        (function(TModel): Awaitable<TValue>) $lazy,
        private (function(
            Executor,
            vec<TModel>,
            vec<TCounts>,
            vec<TConstraints>,
        ): Awaitable<vec<TValue>>) $eagerWithOptions,
        (function(TModel, RelationLabel<TModel, TValue>, TValue): void) $assign,
        (function(mixed): TValue) $decode,
        (function(TModel, RelationLabel<TModel, TValue>): TValue) $cached,
    )[write_props] {
        parent::__construct(
            $name,
            $lazy,
            ($db, $models, $counts)[defaults] ==>
                $eagerWithOptions($db, $models, $counts, vec[]),
            $assign,
            $decode,
            $cached,
        );
    }

    public function constrain(TConstraints $constraints): this {
        $selection = $this->newEagerLoadSelection();
        $selection->constraints[] = $constraints;
        return $selection;
    }

    <<__Override>>
    protected function loadEagerValues(
        Executor $db,
        vec<TModel> $models,
    ): Awaitable<vec<TValue>> {
        return ($this->eagerWithOptions)(
            $db,
            $models,
            $this->eagerLoadCounts(),
            Vec\reverse($this->constraints),
        );
    }
}
