namespace Hacklar;

use namespace HH\Lib\{C, Vec};

// Invariance ties the cached value to this relation's result type.
/* HAKANA_IGNORE[MissingFinalOrAbstract] Generated labels add a typed related model. */
class RelationLabel<TModel, TValue> extends NamedRelation<TModel> {
    public function __construct(
        string $name,
        private (function(TModel): Awaitable<TValue>) $lazy,
        private (function(
            Executor,
            vec<TModel>,
        ): Awaitable<vec<TValue>>) $eager,
        private (function(
            TModel,
            RelationLabel<TModel, TValue>,
            TValue,
        ): void) $assign,
        private (function(mixed): TValue) $decode,
    )[write_props] {
        parent::__construct($name);
    }

    public function loadLazily(TModel $model): Awaitable<TValue> {
        return ($this->lazy)($model);
    }

    <<__Override>>
    public async function relatedModelsFor(
        TModel $model,
    ): Awaitable<vec<mixed>> {
        $value = await ($this->lazy)($model);
        if ($value is null) return vec[];
        if ($value is Traversable<_>) return vec($value);
        return vec[$value];
    }

    <<__Override>>
    public function eagerLoadIdentity(): RelationLabel<TModel, TValue> {
        return $this;
    }

    protected function loadEagerValues(
        Executor $db,
        vec<TModel> $models,
    ): Awaitable<vec<TValue>> {
        return ($this->eager)($db, $models);
    }

    <<__Override>>
    public async function loadEagerly(
        Executor $db,
        vec<TModel> $models,
        ?(function(TModel): bool) $shouldLoad = null,
    ): Awaitable<void> {
        if ($shouldLoad is nonnull) $models = Vec\filter($models, $shouldLoad);
        if (C\is_empty($models)) return;

        $values = await $this->loadEagerValues($db, $models);
        $label = $this->eagerLoadIdentity();
        foreach ($models as $index => $model) {
            if ($shouldLoad is null || $shouldLoad($model))
                ($this->assign)($model, $label, $values[$index]);
        }
    }

    // Caches a value for this relation on the model, as eager loading does.
    public function assign(TModel $model, TValue $value): void {
        ($this->assign)($model, $this->eagerLoadIdentity(), $value);
    }

    public function read(mixed $value): TValue {
        return ($this->decode)($value);
    }
}
