namespace Hacklar;

use namespace HH\Lib\Vec;

<<__Sealed(ConstrainedMorphToRelationLabel::class)>>
class CountableMorphToRelationLabel<TModel, TValue, TCounts>
    extends MorphToRelationLabel<TModel, TValue>
    implements ProjectedEagerLoad {
    private vec<TCounts> $counts = vec[];
    private ?RelationLabel<TModel, TValue> $base = null;

    public function __construct(
        string $name,
        (function(TModel): Awaitable<TValue>) $lazy,
        private (function(
            Executor,
            vec<TModel>,
            vec<TCounts>,
        ): Awaitable<vec<TValue>>) $eagerWithCounts,
        (function(TModel, RelationLabel<TModel, TValue>, TValue): void) $assign,
        (function(mixed): TValue) $decode,
        (function(TModel, RelationLabel<TModel, TValue>): TValue) $cached,
    )[write_props] {
        parent::__construct(
            $name,
            $lazy,
            ($db, $models)[defaults] ==> $eagerWithCounts($db, $models, vec[]),
            $assign,
            $decode,
            $cached,
        );
    }

    public function morphWithCount(TCounts $counts): this {
        $selection = $this->newEagerLoadSelection();
        $selection->counts[] = $counts;
        return $selection;
    }

    protected function newEagerLoadSelection(): this {
        $selection = clone $this;
        $selection->base ??= $this;
        return $selection;
    }

    protected function eagerLoadCounts(): vec<TCounts> {
        return Vec\reverse($this->counts);
    }

    public function hasEagerLoadProjection(): bool {
        return $this->base is nonnull;
    }

    <<__Override>>
    public function eagerLoadIdentity(): RelationLabel<TModel, TValue> {
        return $this->base ?? $this;
    }

    <<__Override>>
    protected function loadEagerValues(
        Executor $db,
        vec<TModel> $models,
    ): Awaitable<vec<TValue>> {
        return ($this->eagerWithCounts)($db, $models, $this->eagerLoadCounts());
    }
}
