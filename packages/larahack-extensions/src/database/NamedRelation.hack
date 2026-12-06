namespace Lara;

abstract class NamedRelation<TModel> {
    public function __construct(private string $name)[write_props] {}

    final public function name(): string {
        return $this->name;
    }

    abstract public function loadEagerly(
        Executor $db,
        vec<TModel> $models,
        ?(function(TModel): bool) $shouldLoad = null,
    ): Awaitable<void>;
}
