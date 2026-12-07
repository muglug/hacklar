namespace Hacklar;

interface EagerLoad<TModel> {
    public function name(): string;

    public function eagerLoad(
        Executor $db,
        vec<TModel> $models,
        EagerLoadState $state,
    ): Awaitable<void>;
}

interface ProjectedEagerLoad {
    public function hasEagerLoadProjection(): bool;
}
