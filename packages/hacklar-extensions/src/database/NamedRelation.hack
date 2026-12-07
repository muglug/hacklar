namespace Hacklar;

abstract class NamedRelation<TModel> implements EagerLoad<TModel> {
    public function __construct(private string $name)[write_props] {}

    final public function name(): string {
        return $this->name;
    }

    final public function eagerLoad(
        Executor $db,
        vec<TModel> $models,
        EagerLoadState $state,
    ): Awaitable<void> {
        return $state->load($db, $this, $models);
    }

    public function eagerLoadIdentity(): NamedRelation<TModel> {
        return $this;
    }

    abstract public function loadEagerly(
        Executor $db,
        vec<TModel> $models,
        ?(function(TModel): bool) $shouldLoad = null,
    ): Awaitable<void>;
}
