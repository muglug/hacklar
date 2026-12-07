namespace Illuminate\Container;

use namespace HH\Lib\{C, Vec};

type BeforeResolutionCallback = (function(
    classname<nonnull>,
    \Illuminate\Container\Container,
): void);

type ResolutionCallback = (function(
    nonnull,
    \Illuminate\Container\Container,
): void);

type ServiceExtender = (function(
    nonnull,
    \Illuminate\Container\Container,
): nonnull);

type ReboundCallback = (function(
    \Illuminate\Container\Container,
    nonnull,
): void);

type ContextualFactory = (function(\Illuminate\Container\Container): nonnull);
type ServiceAlias = shape(
    'type' => classname<nonnull>,
    'resolve' => (function(\Illuminate\Container\Container, bool): nonnull),
    'accepts' => (function(nonnull): bool),
);

type ReboundRegistration = shape(
    'resolve' => (function(\Illuminate\Container\Container): nonnull),
    'callbacks' => vec<ReboundCallback>,
);

// Reified service keys preserve interface types across registration and resolution.
final class Container {
    private dict<string, shape(
        'factory' => (function(\Illuminate\Container\Container): nonnull),
        'shared' => bool,
    )> $bindings = dict[];
    private dict<string, nonnull> $instances = dict[];
    private keyset<string> $scopedInstances = keyset[];
    private dict<string, ServiceAlias> $aliases = dict[];
    private dict<string, dict<string, ContextualFactory>> $contextual = dict[];
    private vec<string> $buildStack = vec[];
    private dict<string, vec<ServiceExtender>> $extenders = dict[];
    private keyset<string> $resolved = keyset[];
    private keyset<string> $resolving = keyset[];
    private keyset<string> $notifyingBeforeResolution = keyset[];
    private vec<BeforeResolutionCallback> $globalBeforeResolvingCallbacks =
        vec[];
    private dict<string, vec<BeforeResolutionCallback>>
        $beforeResolvingCallbacks = dict[];
    private vec<ResolutionCallback> $globalResolvingCallbacks = vec[];
    private vec<ResolutionCallback> $globalAfterResolvingCallbacks = vec[];
    private dict<string, vec<ResolutionCallback>> $resolvingCallbacks = dict[];
    private dict<string, vec<ResolutionCallback>> $afterResolvingCallbacks =
        dict[];

    private dict<string, ReboundRegistration> $reboundRegistrations = dict[];
    // Active lookups defer a rebound until they have selected the final value.
    private dict<string, ?vec<ReboundCallback>> $reboundPending = dict[];
    private keyset<string> $notifyingRebound = keyset[];
    private static ?\Illuminate\Container\Container $instance = null;
    private dict<string, vec<(function(
        \Illuminate\Container\Container,
    ): nonnull)>> $tags = dict[];
    private dict<string, (function(
        nonnull,
        \Illuminate\Container\Container,
    ): mixed)> $methodBindings = dict[];
    private ?(function(vec<string>): bool) $environmentResolver = null;

    public function __construct(
        private ?(function(string): void) $loadDeferred = null,
        private ?(function(string): bool) $hasDeferred = null,
    ) {}

    private static function key<reify T as nonnull>(): string {
        return (string)\HH\ReifiedGenerics\get_classname<T>();
    }

    public function when<reify TConsumer as nonnull>(
    ): ContextualBindingBuilder<nothing> {
        return new ContextualBindingBuilder(
            $this,
            \HH\ReifiedGenerics\get_classname<TConsumer>(),
        );
    }

    public function addContextualBinding<reify T as nonnull>(
        classname<nonnull> $consumer,
        (function(\Illuminate\Container\Container): T) $factory,
    ): void {
        $name = (string)$consumer;
        $context = $this->canonicalKey($name, $this->aliasTarget($name));
        $service = (string)$this->getAlias<T>();
        $this->contextual[$context] ??= dict[];
        $this->contextual[$context][$service] = $factory;
    }

    private function getContextualConcrete(
        string $abstract,
    ): ?ContextualFactory {
        if (C\is_empty($this->contextual)) return null;
        return $this->findInContextualBindings($abstract);
    }

    // The contextual factory the class being built declared for a service.
    protected function findInContextualBindings(
        string $abstract,
    ): ?ContextualFactory {
        $context = C\last($this->buildStack);
        return $context is null
            ? null
            : ($this->contextual[$context][$abstract] ?? null);
    }

    public function alias<
        <<__Enforceable>> reify TTarget as nonnull,
        reify TAlias as nonnull,
    >(): void where TTarget as TAlias {
        $key = self::key<TAlias>();
        invariant(
            !C\contains_key($this->resolving, $key) &&
                !C\contains_key($this->notifyingRebound, $key),
            'Cannot alias a service during resolution or rebound callbacks',
        );
        $type = \HH\ReifiedGenerics\get_classname<TTarget>();
        $cursor = (string)$type;
        while (true) {
            if ($cursor === $key) {
                throw new \LogicException('Circular service alias for '.$key);
            }
            $next = $this->aliases[$cursor] ?? null;
            if ($next is null) break;
            $cursor = (string)$next['type'];
        }
        $this->aliases[$key] = shape(
            'type' => $type,
            'resolve' => (
                \Illuminate\Container\Container $container,
                bool $withContext,
            ): nonnull ==> $container->makeService<TTarget>($withContext),
            'accepts' => (nonnull $value): bool ==> $value is TTarget,
        );
    }

    public function isAlias<reify T as nonnull>(): bool {
        return C\contains_key($this->aliases, self::key<T>());
    }

    public function getAlias<reify T as nonnull>(): classname<nonnull> {
        $type = \HH\ReifiedGenerics\get_classname<T>();
        $target = $this->aliasTarget((string)$type);
        return $target is nonnull ? $target['type'] : $type;
    }

    private function aliasTarget(string $key): ?ServiceAlias {
        $target = null;
        while (true) {
            $alias = $this->aliases[$key] ?? null;
            if ($alias is null) return $target;
            $target = $alias;
            $key = (string)$alias['type'];
        }
    }

    private function canonicalKey(string $key, ?ServiceAlias $target): string {
        return $target is nonnull ? (string)$target['type'] : $key;
    }

    public function bound<reify T as nonnull>(): bool {
        return $this->boundKey(self::key<T>());
    }

    private function boundKey(string $key): bool {
        if (
            C\contains_key($this->bindings, $key) ||
            C\contains_key($this->instances, $key) ||
            C\contains_key($this->aliases, $key)
        ) return true;
        return $this->hasPendingDeferred($key);
    }

    private function hasPendingDeferred(string $key): bool {
        $hasDeferred = $this->hasDeferred;
        return $hasDeferred is nonnull && $hasDeferred($key);
    }

    public function has<reify T as nonnull>(): bool {
        return $this->bound<T>();
    }

    public function resolved<reify T as nonnull>(): bool {
        $key = (string)$this->getAlias<T>();
        return C\contains_key($this->resolved, $key) ||
            C\contains_key($this->instances, $key);
    }

    public function isShared<reify T as nonnull>(): bool {
        $key = self::key<T>();
        return C\contains_key($this->instances, $key) ||
            ($this->bindings[$key]['shared'] ?? false);
    }

    public function bind<reify T as nonnull>(
        (function(\Illuminate\Container\Container): T) $factory,
        bool $shared = false,
    ): void {
        $this->bindFactory<T>($factory, $shared, false);
    }

    private function bindFactory<reify T as nonnull>(
        (function(\Illuminate\Container\Container): T) $factory,
        bool $shared,
        bool $scoped,
    ): void {
        $key = self::key<T>();
        invariant(
            !C\contains_key($this->resolving, $key),
            'Cannot rebind a service during resolution',
        );
        invariant(
            !C\contains_key($this->notifyingRebound, $key),
            'Cannot rebind a service during rebound callbacks',
        );
        unset($this->instances[$key]);
        unset($this->aliases[$key]);
        $this->bindings[$key] =
            shape('factory' => $factory, 'shared' => $shared);
        if ($scoped) $this->scopedInstances[] = $key;
        if (C\contains_key($this->resolved, $key)) $this->rebound($key);
    }

    public function bindIf<reify T as nonnull>(
        (function(\Illuminate\Container\Container): T) $factory,
        bool $shared = false,
    ): void {
        if (!$this->bound<T>()) $this->bind<T>($factory, $shared);
    }

    public function singleton<reify T as nonnull>(
        (function(\Illuminate\Container\Container): T) $factory,
    ): void {
        $this->bind<T>($factory, true);
    }

    public function singletonIf<reify T as nonnull>(
        (function(\Illuminate\Container\Container): T) $factory,
    ): void {
        $this->bindIf<T>($factory, true);
    }

    public function scoped<reify T as nonnull>(
        (function(\Illuminate\Container\Container): T) $factory,
    ): void {
        $this->bindFactory<T>($factory, true, true);
    }

    public function scopedIf<reify T as nonnull>(
        (function(\Illuminate\Container\Container): T) $factory,
    ): void {
        if (!$this->bound<T>()) $this->scoped<T>($factory);
    }

    public function instance<reify T as nonnull>(T $value): void {
        $key = self::key<T>();
        invariant(
            !C\contains_key($this->resolving, $key),
            'Cannot replace a service during resolution',
        );
        invariant(
            !C\contains_key($this->notifyingRebound, $key),
            'Cannot replace a service during rebound callbacks',
        );
        $notify = C\contains_key($this->reboundRegistrations, $key) &&
            $this->bound<T>();
        unset($this->aliases[$key]);
        $this->instances[$key] = $value;
        if ($notify) $this->rebound($key);
    }

    public function extend<<<__Enforceable>> reify T as nonnull>(
        (function(T, \Illuminate\Container\Container): T) $extender,
    ): void {
        $requested = self::key<T>();
        $target = $this->aliasTarget($requested);
        $key = $this->canonicalKey($requested, $target);
        invariant(
            !C\contains_key($this->resolving, $key),
            'Cannot extend a service during resolution',
        );
        invariant(
            !C\contains_key($this->notifyingRebound, $key),
            'Cannot extend a service during rebound callbacks',
        );

        $instance = $this->instances[$key] ?? null;
        if ($instance is nonnull) {
            $this->resolving[] = $key;
            try {
                $replacement = $extender($instance as T, $this);
                invariant(
                    $target is null || ($target['accepts'])($replacement),
                    'Extender for %s must return the aliased type %s',
                    $requested,
                    $key,
                );
                $this->instances[$key] = $replacement;
            } finally {
                unset($this->resolving[$key]);
            }
            $this->rebound($key);
            return;
        }

        $this->extenders[$key] ??= vec[];
        $this->extenders[$key][] = (
            nonnull $value,
            \Illuminate\Container\Container $container,
        ): nonnull ==> $extender($value as T, $container);
        if (C\contains_key($this->resolved, $key)) $this->rebound($key);
    }

    public function forgetExtenders<reify T as nonnull>(): void {
        unset($this->extenders[(string)$this->getAlias<T>()]);
    }

    public function rebinding<<<__Enforceable>> reify T as nonnull>(
        (function(\Illuminate\Container\Container, T): void) $callback,
    ): ?T {
        $requested = self::key<T>();
        $target = $this->aliasTarget($requested);
        $key = $this->canonicalKey($requested, $target);
        $resolve = (\Illuminate\Container\Container $container): nonnull ==>
            $target is nonnull
                ? ($target['resolve'])($container, false)
                : $container->makeService<T>(false);
        $this->reboundRegistrations[$key] ??= shape(
            'resolve' => $resolve,
            'callbacks' => vec[],
        );
        $this->reboundRegistrations[$key]['callbacks'][] = (
            \Illuminate\Container\Container $container,
            nonnull $value,
        ): void ==> {
            $callback($container, $value as T);
        };

        return $this->boundKey($key) ? $resolve($this) as T : null;
    }

    public function refresh<<<__Enforceable>> reify T as nonnull>(
        (function(T): void) $assign,
    ): ?T {
        return $this->rebinding<T>((
            \Illuminate\Container\Container $_container,
            T $value,
        ): void ==> {
            $assign($value);
        });
    }

    protected function rebound(string $abstract): void {
        $registration = $this->reboundRegistrations[$abstract] ?? null;
        if ($registration is null) return;
        $callbacks = $registration['callbacks'];
        if (C\contains_key($this->reboundPending, $abstract)) {
            $this->reboundPending[$abstract] ??= $callbacks;
            return;
        }

        $this->reboundPending[$abstract] = $callbacks;
        try {
            $value = ($registration['resolve'])($this);
            $this->fireReboundCallbacks($abstract, $callbacks, $value);
        } finally {
            unset($this->reboundPending[$abstract]);
        }
    }

    private function fireReboundCallbacks(
        string $key,
        vec<ReboundCallback> $callbacks,
        nonnull $value,
    ): void {
        $this->notifyingRebound[] = $key;
        try {
            foreach ($callbacks as $callback)
                $callback($this, $value);
        } finally {
            unset($this->notifyingRebound[$key]);
        }
    }

    public function beforeResolving<reify T as nonnull>(
        BeforeResolutionCallback $callback,
    ): void {
        $key = (string)$this->getAlias<T>();
        $this->beforeResolvingCallbacks[$key] ??= vec[];
        $this->beforeResolvingCallbacks[$key][] = $callback;
    }

    public function beforeResolvingAny(
        BeforeResolutionCallback $callback,
    ): void {
        $this->globalBeforeResolvingCallbacks[] = $callback;
    }

    public function resolving<<<__Enforceable>> reify T as nonnull>(
        (function(T, \Illuminate\Container\Container): void) $callback,
    ): void {
        $requested = self::key<T>();
        $target = $this->aliasTarget($requested);
        $key = $this->canonicalKey($requested, $target);
        $this->resolvingCallbacks[$key] ??= vec[];
        $this->resolvingCallbacks[$key][] =
            self::forService<T>($callback, $target);
    }

    public function afterResolving<<<__Enforceable>> reify T as nonnull>(
        (function(T, \Illuminate\Container\Container): void) $callback,
    ): void {
        $requested = self::key<T>();
        $target = $this->aliasTarget($requested);
        $key = $this->canonicalKey($requested, $target);
        $this->afterResolvingCallbacks[$key] ??= vec[];
        $this->afterResolvingCallbacks[$key][] =
            self::forService<T>($callback, $target);
    }

    public function resolvingAny(ResolutionCallback $callback): void {
        $this->globalResolvingCallbacks[] = $callback;
    }

    public function afterResolvingAny(ResolutionCallback $callback): void {
        $this->globalAfterResolvingCallbacks[] = $callback;
    }

    private static function forService<<<__Enforceable>> reify T as nonnull>(
        (function(T, \Illuminate\Container\Container): void) $callback,
        ?ServiceAlias $target,
    ): ResolutionCallback {
        return (
            nonnull $value,
            \Illuminate\Container\Container $container,
        ): void ==> {
            if (
                $value is T && ($target is null || ($target['accepts'])($value))
            ) {
                $callback($value, $container);
            }
        };
    }

    private function fireBeforeResolutionCallbacks(
        classname<nonnull> $type,
        string $key,
    ): void {
        if (
            C\is_empty($this->globalBeforeResolvingCallbacks) &&
            !C\contains_key($this->beforeResolvingCallbacks, $key)
        ) return;
        invariant(
            !C\contains_key($this->notifyingBeforeResolution, $key),
            'Circular service dependency %s',
            $key,
        );
        $this->notifyingBeforeResolution[] = $key;
        try {
            foreach ($this->globalBeforeResolvingCallbacks as $callback) {
                $callback($type, $this);
            }
            foreach (
                $this->beforeResolvingCallbacks[$key] ?? vec[] as $callback
            ) {
                $callback($type, $this);
            }
        } finally {
            unset($this->notifyingBeforeResolution[$key]);
        }
    }

    private function fireResolutionCallbacks(nonnull $value): void {
        foreach ($this->globalResolvingCallbacks as $callback) {
            $callback($value, $this);
        }
        foreach ($this->resolvingCallbacks as $callbacks) {
            foreach ($callbacks as $callback)
                $callback($value, $this);
        }
        foreach ($this->globalAfterResolvingCallbacks as $callback) {
            $callback($value, $this);
        }
        foreach ($this->afterResolvingCallbacks as $callbacks) {
            foreach ($callbacks as $callback)
                $callback($value, $this);
        }
    }

    public function get<<<__Enforceable>> reify T as nonnull>(): T {
        return $this->make<T>();
    }

    public function make<<<__Enforceable>> reify T as nonnull>(): T {
        return $this->makeService<T>(true);
    }

    private function makeService<<<__Enforceable>> reify T as nonnull>(
        bool $withContext,
    ): T {
        $type = \HH\ReifiedGenerics\get_classname<T>();
        $key = (string)$type;
        $target = $this->aliasTarget($key);
        if ($target is nonnull)
            return ($target['resolve'])($this, $withContext) as T;

        if (C\contains_key($this->reboundPending, $key)) {
            list($value, $_contextual) =
                $this->resolve<T>($type, $key, $withContext);
            return $value;
        }

        $this->reboundPending[$key] = null;
        try {
            list($value, $contextual) =
                $this->resolve<T>($type, $key, $withContext);
            $callbacks = $this->reboundPending[$key];
            if ($callbacks is nonnull) {
                $rebound = $value;
                if ($contextual) {
                    // Rebinding observers track the ordinary service.
                    list($rebound, $_context) =
                        $this->resolve<T>($type, $key, false, false);
                }
                $this->fireReboundCallbacks($key, $callbacks, $rebound);
            }
            return $value;
        } finally {
            unset($this->reboundPending[$key]);
        }
    }

    private function resolve<<<__Enforceable>> reify T as nonnull>(
        classname<T> $type,
        string $key,
        bool $withContext,
        bool $fireBeforeCallbacks = true,
    ): (T, bool) {
        $loadDeferred = $this->loadDeferred;
        if (
            $loadDeferred is nonnull &&
            !C\contains_key($this->instances, $key) &&
            (
                !C\contains_key($this->bindings, $key) ||
                $this->hasPendingDeferred($key)
            )
        ) {
            $loadDeferred($key);
            $target = $this->aliasTarget($key);
            if ($target is nonnull)
                return tuple(
                    ($target['resolve'])($this, $withContext) as T,
                    false,
                );
        }

        if ($fireBeforeCallbacks)
            $this->fireBeforeResolutionCallbacks($type, $key);
        $contextual = $withContext ? $this->getContextualConcrete($key) : null;
        $existing = $this->instances[$key] ?? null;
        if ($contextual is null && $existing is nonnull)
            return tuple($existing as T, false);
        $binding = $this->bindings[$key] ?? null;
        $factory = $contextual ?? $binding['factory'] ?? null;
        invariant($factory is nonnull, 'Unknown service %s', $key);
        invariant(
            !C\contains_key($this->resolving, $key),
            'Circular service dependency %s',
            $key,
        );
        $this->resolving[] = $key;
        try {
            $value = $this->build($key, $factory) as T;
            foreach ($this->extenders[$key] ?? vec[] as $extender) {
                $value = $extender($value, $this) as T;
            }
            if ($contextual is null && ($binding['shared'] ?? false))
                $this->instances[$key] = $value;
            $this->fireResolutionCallbacks($value);
            if ($contextual is null) $this->resolved[] = $key;
            return tuple($value, $contextual is nonnull);
        } finally {
            unset($this->resolving[$key]);
        }
    }

    private function build(string $key, ContextualFactory $factory): nonnull {
        $this->buildStack[] = $key;
        try {
            return $factory($this);
        } finally {
            $this->buildStack =
                Vec\take($this->buildStack, C\count($this->buildStack) - 1);
        }
    }

    // Restore container registrations if a deferred provider fails partway through.
    public function registerBindings((function(): void) $register): void {
        $bindings = $this->bindings;
        $instances = $this->instances;
        $scopedInstances = $this->scopedInstances;
        $aliases = $this->aliases;
        $contextual = $this->contextual;
        $extenders = $this->extenders;
        $resolved = $this->resolved;
        $globalBeforeResolvingCallbacks = $this->globalBeforeResolvingCallbacks;
        $beforeResolvingCallbacks = $this->beforeResolvingCallbacks;
        $globalResolvingCallbacks = $this->globalResolvingCallbacks;
        $globalAfterResolvingCallbacks = $this->globalAfterResolvingCallbacks;
        $resolvingCallbacks = $this->resolvingCallbacks;
        $afterResolvingCallbacks = $this->afterResolvingCallbacks;
        $reboundRegistrations = $this->reboundRegistrations;
        $reboundPending = $this->reboundPending;
        try {
            $register();
        } catch (\Throwable $failure) {
            $this->bindings = $bindings;
            $this->instances = $instances;
            $this->scopedInstances = $scopedInstances;
            $this->aliases = $aliases;
            $this->contextual = $contextual;
            $this->extenders = $extenders;
            $this->resolved = $resolved;
            $this->globalBeforeResolvingCallbacks =
                $globalBeforeResolvingCallbacks;
            $this->beforeResolvingCallbacks = $beforeResolvingCallbacks;
            $this->globalResolvingCallbacks = $globalResolvingCallbacks;
            $this->globalAfterResolvingCallbacks =
                $globalAfterResolvingCallbacks;
            $this->resolvingCallbacks = $resolvingCallbacks;
            $this->afterResolvingCallbacks = $afterResolvingCallbacks;
            $this->reboundRegistrations = $reboundRegistrations;
            $this->reboundPending = $reboundPending;
            throw $failure;
        }
    }

    public function forgetInstance<reify T as nonnull>(): void {
        unset($this->instances[self::key<T>()]);
    }

    public function forgetInstances(): void {
        $this->instances = dict[];
    }

    public function forgetScopedInstances(): void {
        foreach ($this->scopedInstances as $key) {
            unset($this->instances[$key]);
        }
    }

    public function factory<<<__Enforceable>> reify T as nonnull>(
    ): (function(): T) {
        return () ==> $this->make<T>();
    }

    public static function getInstance(): \Illuminate\Container\Container {
        $instance = self::$instance;
        if ($instance is null) {
            $instance = new \Illuminate\Container\Container();
            self::$instance = $instance;
        }
        return $instance;
    }

    public static function setInstance(
        ?\Illuminate\Container\Container $container = null,
    ): ?\Illuminate\Container\Container {
        self::$instance = $container;
        return $container;
    }

    // Laravel tags abstract names; here each tag keeps the typed resolvers
    // of the services tagged with it.
    public function tag<<<__Enforceable>> reify T as nonnull>(
        string $tag,
        string ...$more
    ): void {
        foreach (Vec\concat(vec[$tag], $more) as $name) {
            $this->tags[$name] ??= vec[];
            $this->tags[$name][] = (
                \Illuminate\Container\Container $c,
            ): nonnull ==> $c->make<T>();
        }
    }

    public function tagged(string $tag): vec<nonnull> {
        return
            Vec\map($this->tags[$tag] ?? vec[], $resolve ==> $resolve($this));
    }

    public function getBindings(): dict<string, bool> {
        $bindings = dict[];
        foreach ($this->bindings as $key => $binding) {
            $bindings[$key] = $binding['shared'];
        }
        return $bindings;
    }

    public function getExtenders<reify T as nonnull>(): vec<ServiceExtender> {
        return $this->extenders[(string)$this->getAlias<T>()] ?? vec[];
    }

    public function bindMethod(
        string $method,
        (function(nonnull, \Illuminate\Container\Container): mixed) $callback,
    ): void {
        $this->methodBindings[$method] = $callback;
    }

    public function hasMethodBinding(string $method): bool {
        return C\contains_key($this->methodBindings, $method);
    }

    public function callMethodBinding(
        string $method,
        nonnull $instance,
    ): mixed {
        $callback = $this->methodBindings[$method] ?? null;
        invariant($callback is nonnull, 'No binding for method %s', $method);
        return $callback($instance, $this);
    }

    public function resolveEnvironmentUsing(
        ?(function(vec<string>): bool) $callback,
    ): void {
        $this->environmentResolver = $callback;
    }

    public function currentEnvironmentIs(string ...$environments): bool {
        $resolver = $this->environmentResolver;
        return $resolver is nonnull && $resolver(vec($environments));
    }

    public function flush(): void {
        invariant(
            C\is_empty($this->resolving),
            'Cannot flush the container during resolution',
        );
        $this->bindings = dict[];
        $this->aliases = dict[];
        $this->contextual = dict[];
        $this->tags = dict[];
        $this->methodBindings = dict[];
        $this->forgetInstances();
        $this->scopedInstances = keyset[];
        $this->resolved = keyset[];
    }
}
