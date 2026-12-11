namespace Hacklar;

type RouteModelResolver<T> = (function(string, ?string): Awaitable<?T>);
type ChildRouteModelResolver<TParent, T> = (function(
    TParent,
    string,
    ?string,
): Awaitable<?T>);

final class RouteModelBinding {
    private ?RouteModelResolver<nonnull> $resolveSoftDeletable = null;
    private ?(function(mixed): bool) $isCase = null;

    private function __construct(
        private string $model,
        private ?classname<nonnull> $class,
        private RouteModelResolver<nonnull> $resolve,
        private ?ChildRouteModelResolver<nonnull, nonnull> $resolveChild,
    ) {}

    // Laravel's implicit backed-enum binding: the raw value is coerced to
    // a case of the enum, and an unknown case throws
    // BackedEnumCaseNotFoundException (a 404 through the handler).
    public static function forEnum<TEnum as arraykey>(
        \HH\enumname<TEnum> $enum,
    ): RouteModelBinding {
        $type = \HH\classname_to_class($enum);
        $name = \HH\class_to_classname($type);
        $binding = new self(
            (string)$name,
            null,
            async (string $value, ?string $_field): Awaitable<TEnum> ==> {
                $case = $type::coerce($value);
                if ($case is null) {
                    throw
                        new \Illuminate\Routing\Exceptions\BackedEnumCaseNotFoundException(
                            (string)$name,
                            $value,
                        );
                }
                return $case;
            },
            null,
        );
        $binding->isCase = (mixed $value): bool ==>
            $value is arraykey && $type::isValid($value);
        return $binding;
    }

    // Laravel's resolveSoftDeletableRouteBinding: the resolver used when
    // the route allows trashed bindings (Route::withTrashed()).
    public function withSoftDeletable<<<__Enforceable>> reify T as nonnull>(
        RouteModelResolver<T> $resolve,
    ): RouteModelBinding {
        invariant(
            \HH\ReifiedGenerics\get_classname<T>() === $this->model,
            'The soft-deletable resolver must resolve %s',
            $this->model,
        );
        $binding = clone $this;
        $binding->resolveSoftDeletable = $resolve;
        return $binding;
    }

    // The bound class or enum name.
    public function type(): string {
        return $this->model;
    }

    // Whether an already-bound parameter value is of the bound type.
    public function accepts(mixed $value): bool {
        $isCase = $this->isCase;
        if ($isCase is nonnull) return $isCase($value);
        return $value is nonnull && \is_a($value, $this->model);
    }

    public static function forModel<<<__Enforceable>> reify T as nonnull>(
        RouteModelResolver<T> $resolve,
    ): RouteModelBinding {
        $class = \HH\ReifiedGenerics\get_classname<T>();
        return new self($class, $class, $resolve, null);
    }

    public static function forChild<
        <<__Enforceable>> reify TParent as nonnull,
        <<__Enforceable>> reify T as nonnull,
    >(
        RouteModelResolver<T> $resolve,
        ChildRouteModelResolver<TParent, T> $resolveChild,
    ): RouteModelBinding {
        $class = \HH\ReifiedGenerics\get_classname<T>();
        return new self(
            $class,
            $class,
            $resolve,
            (nonnull $parent, string $value, ?string $field) ==>
                $resolveChild($parent as TParent, $value, $field),
        );
    }

    public function model(): classname<nonnull> {
        $class = $this->class;
        invariant($class is nonnull, '%s is an enum binding', $this->model);
        return $class;
    }

    public function resolve(
        string $value,
        ?string $field,
    ): Awaitable<?nonnull> {
        $resolve = $this->resolve;
        return $resolve($value, $field);
    }

    // The resolver for a route that allows trashed bindings; models
    // without a soft-deletable resolver resolve as usual.
    public function resolveSoftDeletable(
        string $value,
        ?string $field,
    ): Awaitable<?nonnull> {
        $resolve = $this->resolveSoftDeletable ?? $this->resolve;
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
