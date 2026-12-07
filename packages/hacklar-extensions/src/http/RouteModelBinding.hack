namespace Hacklar;

type RouteModelResolver<T> = (function(string, ?string): Awaitable<?T>);
type ChildRouteModelResolver<TParent, T> = (function(
    TParent,
    string,
    ?string,
): Awaitable<?T>);

final class RouteModelBinding {
    private function __construct(
        private classname<nonnull> $model,
        private RouteModelResolver<nonnull> $resolve,
        private ?ChildRouteModelResolver<nonnull, nonnull> $resolveChild,
    ) {}

    public static function forModel<<<__Enforceable>> reify T as nonnull>(
        RouteModelResolver<T> $resolve,
    ): RouteModelBinding {
        return new self(\HH\ReifiedGenerics\get_classname<T>(), $resolve, null);
    }

    public static function forChild<
        <<__Enforceable>> reify TParent as nonnull,
        <<__Enforceable>> reify T as nonnull,
    >(
        RouteModelResolver<T> $resolve,
        ChildRouteModelResolver<TParent, T> $resolveChild,
    ): RouteModelBinding {
        return new self(
            \HH\ReifiedGenerics\get_classname<T>(),
            $resolve,
            (nonnull $parent, string $value, ?string $field) ==>
                $resolveChild($parent as TParent, $value, $field),
        );
    }

    public function model(): classname<nonnull> {
        return $this->model;
    }

    public function resolve(
        string $value,
        ?string $field,
    ): Awaitable<?nonnull> {
        $resolve = $this->resolve;
        return $resolve($value, $field);
    }

    public function resolveChild(
        nonnull $parent,
        string $value,
        ?string $field,
    ): Awaitable<?nonnull> {
        $resolveChild = $this->resolveChild;
        invariant(
            $resolveChild is nonnull,
            'A scoped route requires a child resolver for %s',
            $this->model,
        );
        return $resolveChild($parent, $value, $field);
    }
}
