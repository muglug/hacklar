namespace Laravel\Inertia;

type PropOptions = shape(
    ?'load' => \Laravel\Inertia\PropLoad,
    ?'group' => string,
    ?'rescue' => bool,
    ?'merge' => \Laravel\Inertia\PropMerge,
    ?'path' => string,
    ?'match' => string,
    ?'once' => string,
    ?'expires_at_ms' => int,
    ?'scroll' => (function(mixed): \Laravel\Inertia\ScrollInfo),
    ?'live' => \Laravel\Inertia\LiveProp,
);

final class InertiaProp {
    public function __construct(
        public (function(): Awaitable<mixed>) $resolve,
        public \Laravel\Inertia\PropOptions $options = shape(),
    ) {}
}
