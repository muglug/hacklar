namespace Lara;

// Invariance ties the cached value to this relation's result type.
final class RelationLabel<TModel, TValue> extends NamedRelation<TModel> {
    public function __construct(
        string $name,
        private (function(TModel): Awaitable<TValue>) $lazy,
        private (function(TModel): Awaitable<TValue>) $eager,
        private (function(mixed): TValue) $decode,
    )[write_props] {
        parent::__construct($name);
    }

    public function loadLazily(TModel $model): Awaitable<TValue> {
        return ($this->lazy)($model);
    }

    <<__Override>>
    public function loadEagerly(TModel $model): Awaitable<TValue> {
        return ($this->eager)($model);
    }

    public function read(mixed $value): TValue {
        return ($this->decode)($value);
    }
}
