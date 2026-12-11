namespace Illuminate\Container;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Container\Attributes\{Bind, Scoped, Singleton};
use type Illuminate\Contracts\Container\{
    BindingResolutionException,
    CircularDependencyException,
};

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
    'resolve' => (function(
        \Illuminate\Container\Container,
        bool,
        dict<string, mixed>,
    ): nonnull),
    'accepts' => (function(nonnull): bool),
);

type ReboundRegistration = shape(
    'resolve' => (function(\Illuminate\Container\Container): nonnull),
    'callbacks' => vec<ReboundCallback>,
);

// Any contextual attribute, whatever it resolves to.
type AnyAttribute = \Illuminate\Contracts\Container\ContextualAttribute<mixed>;

type ContextualAttributeHandler = (function(
    AnyAttribute,
    \Illuminate\Container\Container,
): mixed);

/**
 * Laravel's service container, keyed by type.
 *
 * Reified service keys preserve interface types across registration and
 * resolution; generic arguments are erased from the key. Hack cannot build
 * an object from a class name or read constructor types without
 * reflection, and the project allows no runtime magic, so every service
 * has an explicit factory and the container never autowires. What follows
 * from that:
 *
 * - BoundMethod is not ported: it injects a callable's parameters by
 *   reflecting on them. call() and wrap() pass the container to a closure
 *   instead, and bindMethod() keeps Laravel's Class@method bindings.
 * - Parameter overrides from make($abstract, $parameters) reach a factory
 *   through getParameterOverride() and hasParameterOverride(), which are
 *   public here because a factory, not the container, reads them.
 * - Contextual attributes on constructor parameters are not read: the
 *   container does not reflect on parameters. Each attribute resolves
 *   itself, and a factory calls resolveFromAttribute(new Config('app.name'))
 *   so whenHasAttribute() handlers still apply.
 * - Class attributes are read with ReflectionClass::getAttributeClass, once
 *   per class, as the queue and model attributes are: Singleton and Scoped
 *   share a bound class, Bind binds an unbound interface to the service
 *   resolved for its concrete class, and afterResolvingAttribute() callbacks
 *   run for resolved objects whose class carries the attribute.
 * - Hack objects cannot implement ArrayAccess, so offsetExists, offsetGet,
 *   offsetSet and offsetUnset are plain methods taking a class name, as
 *   makeClass() does. The magic property accessors are left out; services
 *   are typed and resolved with make<T>().
 * - The Foundation application is the only subclass (the class is sealed
 *   to it). It loads deferred providers through the hasDeferredBinding()
 *   and loadDeferredProviderIfNeeded() hooks resolve() and bound() call.
 */
<<__Sealed(\Illuminate\Foundation\Application::class)>>
class Container implements \Illuminate\Contracts\Container\Container {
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
    protected static ?\Illuminate\Container\Container $instance = null;
    private dict<string, vec<(function(
        \Illuminate\Container\Container,
    ): nonnull)>> $tags = dict[];
    private dict<string, (function(
        nonnull,
        \Illuminate\Container\Container,
    ): mixed)> $methodBindings = dict[];
    private ?(function(vec<string>): bool) $environmentResolver = null;
    // The parameter overrides of each make() being resolved, innermost last.
    private vec<dict<string, mixed>> $with = vec[];
    // Each class's Singleton or Scoped attribute: 'singleton', 'scoped' or null.
    private dict<string, ?string> $attributeScopes = dict[];
    private keyset<string> $checkedForAttributeBindings = keyset[];
    private dict<string, ContextualAttributeHandler> $contextualAttributes =
        dict[];
    private vec<ResolutionCallback> $afterResolvingAttributeCallbacks = vec[];
    private dict<string, ?\HH\ClassLikeAttribute> $classAttributes = dict[];

    // Hack-only: whether a deferred provider will still bind the service.
    // Laravel's Application overrides bound() with isDeferredService();
    // here the application overrides this hook, which takes the
    // container's string key.
    protected function hasDeferredBinding(string $_key): bool {
        return false;
    }

    // Load the deferred provider of the service, if it has one. Laravel's
    // Application declares it and calls it from its resolve() override;
    // here resolve() calls it and the application overrides it.
    protected function loadDeferredProviderIfNeeded(string $_abstract): void {}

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
        classname<nonnull> $concrete,
        (function(\Illuminate\Container\Container): T) $factory,
    ): void {
        $name = (string)$concrete;
        $context = $this->canonicalKey($name, $this->aliasTarget($name));
        $service = (string)$this->getAlias<T>();
        $this->contextual[$context] ??= dict[];
        $this->contextual[$context][$service] = $factory;
    }

    // The contextual factory for a service, under its own name or, for an
    // alias, under the service it points to.
    private function contextualFor(string $key): ?ContextualFactory {
        $contextual = $this->getContextualConcrete($key);
        if ($contextual is nonnull) return $contextual;
        $target = $this->aliasTarget($key);
        return $target is null
            ? null
            : $this->getContextualConcrete((string)$target['type']);
    }

    protected function getContextualConcrete(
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
        if ($cursor === $key)
            throw new \LogicException('['.$key.'] is aliased to itself.');
        while (true) {
            if ($cursor === $key) {
                throw new \LogicException(
                    'Circular alias reference for ['.$key.'].',
                );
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
                dict<string, mixed> $parameters,
            ): nonnull ==>
                $container->makeService<TTarget>($withContext, $parameters),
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
        return $this->hasDeferredBinding($key);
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
            ($this->bindings[$key]['shared'] ?? false) ||
            $this->sharedByAttribute(\HH\ReifiedGenerics\get_classname<T>());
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
        $this->dropStaleInstances($key);
        $this->bindings[$key] =
            shape('factory' => $factory, 'shared' => $shared);
        if ($scoped) $this->scopedInstances[] = $key;
        if (C\contains_key($this->resolved, $key)) $this->rebound($key);
    }

    // Drops the shared instance and alias a new binding replaces.
    protected function dropStaleInstances(string $abstract): void {
        unset($this->instances[$abstract]);
        unset($this->aliases[$abstract]);
    }

    // Laravel removes the name from every alias list; aliases here are
    // keyed by the alias, so the name's own alias entry goes.
    protected function removeAbstractAlias(string $searched): void {
        unset($this->aliases[$searched]);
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

    public function instance<reify T as nonnull>(T $value): T {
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
        $this->removeAbstractAlias($key);
        $this->instances[$key] = $value;
        if ($notify) $this->rebound($key);
        return $value;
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
                ? ($target['resolve'])($container, false, dict[])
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

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getReboundCallbacks(
        string $abstract,
    ): vec<ReboundCallback> {
        return $this->reboundRegistrations[$abstract]['callbacks'] ?? vec[];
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

    protected function fireBeforeResolvingCallbacks(
        classname<nonnull> $abstract,
        string $key,
    ): void {
        // Like Laravel, a type's callbacks also run for its subtypes.
        $callbacks = vec[];
        foreach ($this->beforeResolvingCallbacks as $registered => $list) {
            if ($registered === $key || \is_subclass_of($key, $registered)) {
                $callbacks = Vec\concat($callbacks, $list);
            }
        }
        if (
            C\is_empty($this->globalBeforeResolvingCallbacks) &&
            C\is_empty($callbacks)
        ) return;
        if (C\contains_key($this->notifyingBeforeResolution, $key))
            throw new CircularDependencyException(
                'Circular dependency detected while resolving ['.$key.'].',
            );
        $this->notifyingBeforeResolution[] = $key;
        try {
            $this->fireBeforeCallbackArray(
                $abstract,
                $this->globalBeforeResolvingCallbacks,
            );
            $this->fireBeforeCallbackArray($abstract, $callbacks);
        } finally {
            unset($this->notifyingBeforeResolution[$key]);
        }
    }

    protected function fireBeforeCallbackArray(
        classname<nonnull> $abstract,
        vec<BeforeResolutionCallback> $callbacks,
    ): void {
        foreach ($callbacks as $callback) {
            $callback($abstract, $this);
        }
    }

    // The resolving callbacks, then the after-resolving ones, as Laravel
    // fires them for each resolved object.
    private function fireResolutionCallbacks(
        string $abstract,
        nonnull $value,
    ): void {
        $this->fireResolvingCallbacks($abstract, $value);
        $this->fireAfterResolvingCallbacks($abstract, $value);
    }

    protected function fireResolvingCallbacks(
        string $abstract,
        nonnull $object,
    ): void {
        $this->fireCallbackArray($object, $this->globalResolvingCallbacks);
        $this->fireCallbackArray(
            $object,
            $this->getCallbacksForType(
                $abstract,
                $object,
                $this->resolvingCallbacks,
            ),
        );
    }

    protected function fireAfterResolvingCallbacks(
        string $abstract,
        nonnull $object,
    ): void {
        $this->fireCallbackArray($object, $this->globalAfterResolvingCallbacks);
        $this->fireCallbackArray(
            $object,
            $this->getCallbacksForType(
                $abstract,
                $object,
                $this->afterResolvingCallbacks,
            ),
        );
        $this->fireAfterResolvingAttributeCallbacks($object);
    }

    // Laravel passes the object's attributes; here each callback reads the
    // attribute it registered for.
    public function fireAfterResolvingAttributeCallbacks(
        nonnull $object,
    ): void {
        $this->fireCallbackArray(
            $object,
            $this->afterResolvingAttributeCallbacks,
        );
    }

    // The callbacks registered for the service or for a type the object
    // is an instance of. Each callback still checks the value's type, as
    // aliases register under the type they point to.
    protected function getCallbacksForType(
        string $abstract,
        nonnull $object,
        dict<string, vec<ResolutionCallback>> $callbacksPerType,
    ): vec<ResolutionCallback> {
        $results = vec[];
        foreach ($callbacksPerType as $type => $callbacks) {
            if ($type === $abstract || \is_a($object, $type))
                $results = Vec\concat($results, $callbacks);
        }
        return $results;
    }

    protected function fireCallbackArray(
        nonnull $object,
        vec<ResolutionCallback> $callbacks,
    ): void {
        foreach ($callbacks as $callback) {
            $callback($object, $this);
        }
    }

    // Laravel's PSR-11 get(): a failure to resolve a service the container
    // has no entry for becomes an EntryNotFoundException. Laravel wraps any
    // exception; here only a BindingResolutionException is wrapped, so
    // invariant failures and factory errors keep their own type.
    public function get<<<__Enforceable>> reify T as nonnull>(): T {
        try {
            return $this->make<T>();
        } catch (BindingResolutionException $e) {
            if ($this->has<T>()) throw $e;
            throw new EntryNotFoundException(
                (string)\HH\ReifiedGenerics\get_classname<T>(),
                (int)$e->getCode(),
                $e,
            );
        }
    }

    public function make<<<__Enforceable>> reify T as nonnull>(
        dict<string, mixed> $parameters = dict[],
    ): T {
        return $this->makeService<T>(true, $parameters);
    }

    public function makeWith<<<__Enforceable>> reify T as nonnull>(
        dict<string, mixed> $parameters = dict[],
    ): T {
        return $this->make<T>($parameters);
    }

    // Laravel's make() with a class name rather than a type argument, for
    // classes named by attribute arguments (Bind, Give). Without the type
    // argument the result is only known to be nonnull.
    public function makeClass(
        classname<nonnull> $class,
        dict<string, mixed> $parameters = dict[],
    ): nonnull {
        $key = (string)$class;
        $target = $this->aliasTarget($key);
        if ($target is nonnull)
            return ($target['resolve'])($this, true, $parameters);
        list($value, $_contextual) =
            $this->resolve<nonnull>($class, $key, true, true, $parameters);
        return $value;
    }

    // Laravel's $container[$key] reads and writes, by class name.
    public function offsetExists(classname<nonnull> $offset): bool {
        return $this->boundKey((string)$offset);
    }

    public function offsetGet(classname<nonnull> $offset): nonnull {
        return $this->makeClass($offset);
    }

    // Binds the class to the value, as Laravel binds a non-closure value.
    public function offsetSet(
        classname<nonnull> $offset,
        nonnull $value,
    ): void {
        invariant(
            \is_a($value, (string)$offset),
            'The value bound for %s must be an instance of it',
            (string)$offset,
        );
        $name = (string)$offset;
        invariant(
            !C\contains_key($this->resolving, $name),
            'Cannot rebind a service during resolution',
        );
        $this->dropStaleInstances($name);
        $this->bindings[$name] =
            shape('factory' => $_ ==> $value, 'shared' => false);
        if (C\contains_key($this->resolved, $name)) $this->rebound($name);
    }

    public function offsetUnset(classname<nonnull> $offset): void {
        $name = (string)$offset;
        unset($this->bindings[$name]);
        unset($this->instances[$name]);
        unset($this->resolved[$name]);
    }

    private function makeService<<<__Enforceable>> reify T as nonnull>(
        bool $withContext,
        dict<string, mixed> $parameters = dict[],
    ): T {
        $type = \HH\ReifiedGenerics\get_classname<T>();
        $key = (string)$type;
        $target = $this->aliasTarget($key);
        // A contextual binding for the alias itself wins over its target.
        if (
            $target is nonnull &&
            !($withContext && $this->contextualFor($key) is nonnull)
        ) return ($target['resolve'])($this, $withContext, $parameters) as T;

        if (C\contains_key($this->reboundPending, $key)) {
            list($value, $_contextual) =
                $this->resolve<T>($type, $key, $withContext, true, $parameters);
            return $value;
        }

        $this->reboundPending[$key] = null;
        try {
            list($value, $contextual) =
                $this->resolve<T>($type, $key, $withContext, true, $parameters);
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

    protected function resolve<<<__Enforceable>> reify T as nonnull>(
        classname<T> $abstract,
        string $key,
        bool $withContext,
        bool $fireBeforeCallbacks = true,
        dict<string, mixed> $parameters = dict[],
    ): (T, bool) {
        $contextual = $withContext ? $this->contextualFor($key) : null;
        if (
            $contextual is null &&
            !C\contains_key($this->instances, $key) &&
            (
                !C\contains_key($this->bindings, $key) ||
                $this->hasPendingDeferred($key)
            )
        ) {
            $this->loadDeferredProviderIfNeeded($key);
            $target = $this->aliasTarget($key);
            if ($target is nonnull)
                return tuple(
                    ($target['resolve'])($this, $withContext, $parameters) as T,
                    false,
                );
            $contextual = $withContext ? $this->contextualFor($key) : null;
        }

        if ($fireBeforeCallbacks)
            $this->fireBeforeResolvingCallbacks($abstract, $key);
        // Like Laravel, overrides or a contextual factory build a fresh
        // value that is neither taken from nor kept as the shared instance.
        $fresh = $contextual is nonnull || !C\is_empty($parameters);
        $existing = $this->instances[$key] ?? null;
        if (!$fresh && $existing is nonnull)
            return tuple($existing as T, false);
        if (
            $contextual is null &&
            !C\contains_key($this->bindings, $key) &&
            $existing is null
        ) $this->getConcreteBindingFromAttributes($abstract);
        $binding = $this->bindings[$key] ?? null;
        $factory = $contextual ?? $this->getConcrete($key);
        if ($factory is null) throw $this->notInstantiable($key);
        // Like Laravel, a contextual factory may resolve the ordinary service
        // it stands in for, so only ordinary builds guard against cycles.
        $guarded = $contextual is null;
        if ($guarded && C\contains_key($this->resolving, $key))
            throw new CircularDependencyException(
                'Circular dependency detected while resolving ['.$key.'].',
            );
        if ($guarded) $this->resolving[] = $key;
        $canonical = $this->canonicalKey($key, $this->aliasTarget($key));
        try {
            $value = $this->build($key, $factory, $parameters) as T;
            foreach ($this->extenders[$canonical] ?? vec[] as $extender) {
                $value = $extender($value, $this) as T;
            }
            if (
                !$fresh &&
                (
                    ($binding['shared'] ?? false) ||
                    $this->sharedByAttribute($abstract)
                )
            ) $this->instances[$key] = $value;
            $this->fireResolutionCallbacks($key, $value);
            if ($contextual is null) $this->resolved[] = $key;
            return tuple($value, $fresh);
        } finally {
            if ($guarded) unset($this->resolving[$key]);
        }
    }

    // The factory bound for the service, or null. Laravel returns the
    // abstract name when unbound, to autowire it; nothing autowires here.
    protected function getConcrete(string $abstract): ?ContextualFactory {
        return $this->bindings[$abstract]['factory'] ?? null;
    }

    // Whether the service can be built: it has a factory.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isBuildable(string $abstract): bool {
        return $this->getConcrete($abstract) is nonnull;
    }

    // Runs the factory with the service on the build stack and its
    // overrides current. Laravel's build() autowires a class name.
    protected function build(
        string $key,
        ContextualFactory $factory,
        dict<string, mixed> $parameters,
    ): nonnull {
        $this->buildStack[] = $key;
        $this->with[] = $parameters;
        try {
            return $factory($this);
        } finally {
            $this->buildStack =
                Vec\take($this->buildStack, C\count($this->buildStack) - 1);
            $this->with = Vec\take($this->with, C\count($this->with) - 1);
        }
    }

    protected function notInstantiable(
        string $concrete,
    ): BindingResolutionException {
        $message = 'Target ['.$concrete.'] is not instantiable';
        if (!C\is_empty($this->buildStack))
            $message .=
                ' while building ['.Str\join($this->buildStack, ', ').']';
        return new BindingResolutionException($message.'.');
    }

    // The scope a class's Singleton or Scoped attribute gives it, read once.
    private function attributeScope(classname<nonnull> $type): ?string {
        $key = (string)$type;
        if (C\contains_key($this->attributeScopes, $key))
            return $this->attributeScopes[$key];
        $scope = null;
        try {
            $class = new \ReflectionClass(\HH\classname_to_class($type));
            if ($class->getAttributeClass(Singleton::class) is nonnull) {
                $scope = 'singleton';
            } else if ($class->getAttributeClass(Scoped::class) is nonnull) {
                $scope = 'scoped';
            }
        } catch (\ReflectionException $_) {
        }
        $this->attributeScopes[$key] = $scope;
        return $scope;
    }

    private function sharedByAttribute(classname<nonnull> $type): bool {
        $scope = $this->attributeScope($type);
        if ($scope === 'scoped') $this->scopedInstances[] = (string)$type;
        return $scope is nonnull;
    }

    // An unbound interface's Bind attribute binds it to the service
    // resolved for its concrete class (Laravel returns the concrete and
    // binds it in resolve()). Like Laravel, Bind is ignored until an
    // environment resolver is set, and a miss is checked again once one is.
    protected function getConcreteBindingFromAttributes(
        classname<nonnull> $abstract,
    ): void {
        $key = (string)$abstract;
        if (C\contains_key($this->checkedForAttributeBindings, $key)) return;
        $this->checkedForAttributeBindings[] = $key;
        try {
            $bind = (new \ReflectionClass(\HH\classname_to_class($abstract)))
                ->getAttributeClass(Bind::class);
        } catch (\ReflectionException $_) {
            return;
        }
        if ($bind is null) return;
        if ($this->environmentResolver is null) {
            unset($this->checkedForAttributeBindings[$key]);
            return;
        }
        if (
            $bind->environments !== vec['*'] &&
            !$this->currentEnvironmentIs(...$bind->environments)
        ) return;
        $concrete = $bind->concrete;
        $this->bindings[$key] = shape(
            'factory' => (\Illuminate\Container\Container $container) ==>
                $container->makeClass($concrete),
            'shared' => $this->attributeScope($abstract) is nonnull,
        );
        if ($this->attributeScope($abstract) === 'scoped')
            $this->scopedInstances[] = $key;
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

    // Like Laravel, the tagged services resolve lazily, on each iteration.
    public function tagged(string $tag): RewindableGenerator<nonnull> {
        $resolvers = $this->tags[$tag] ?? vec[];
        return new RewindableGenerator(
            () ==> {
                foreach ($resolvers as $resolve) {
                    yield $resolve($this);
                }
            },
            () ==> C\count($resolvers),
        );
    }

    public function getBindings(): dict<string, bool> {
        $bindings = dict[];
        foreach ($this->bindings as $key => $binding) {
            $bindings[$key] = $binding['shared'];
        }
        return $bindings;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getExtenders<reify T as nonnull>(
    ): vec<ServiceExtender> {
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
        $this->attributeScopes = dict[];
        $this->checkedForAttributeBindings = keyset[];
        $this->classAttributes = dict[];
    }

    // Laravel's call() injects a callable's parameters by reflection
    // (BoundMethod). Here the callable receives the container and resolves
    // what it needs; Class@method strings go through bindMethod().
    public function call<T>(
        (function(\Illuminate\Container\Container): T) $callback,
    ): T {
        return $callback($this);
    }

    public function wrap<T>(
        (function(\Illuminate\Container\Container): T) $callback,
    ): (function(): T) {
        return () ==> $this->call($callback);
    }

    // The service the container is building, or null.
    public function currentlyResolving(): ?string {
        return C\last($this->buildStack);
    }

    // The overrides passed to the make() whose factory is running.
    public function getLastParameterOverride(): dict<string, mixed> {
        return C\last($this->with) ?? dict[];
    }

    public function hasParameterOverride(string $name): bool {
        return C\contains_key($this->getLastParameterOverride(), $name);
    }

    public function getParameterOverride(string $name): mixed {
        return $this->getLastParameterOverride()[$name] ?? null;
    }

    // Laravel's whenHasAttribute(): resolveFromAttribute() gives this
    // handler's value for the attribute class instead of the attribute's own.
    public function whenHasAttribute<
        <<__Enforceable>> reify TAttr as \Illuminate\Container\AnyAttribute,
    >(
        (function(TAttr, \Illuminate\Container\Container): mixed) $handler,
    ): void {
        $this->contextualAttributes[
            (string)\HH\ReifiedGenerics\get_classname<TAttr>()
        ] = (
            AnyAttribute $attribute,
            \Illuminate\Container\Container $container,
        ): mixed ==> $handler($attribute as TAttr, $container);
    }

    public function resolveFromAttribute(AnyAttribute $attribute): mixed {
        $handler = $this->contextualAttributes[\get_class($attribute)] ?? null;
        return $handler is nonnull
            ? $handler($attribute, $this)
            : $attribute->resolve($this);
    }

    // Laravel's afterResolvingAttribute(): the callback runs after the
    // container resolves an object whose class carries the attribute.
    public function afterResolvingAttribute<
        <<__Enforceable>> reify TAttribute as \HH\ClassAttribute,
    >(
        (function(
            TAttribute,
            nonnull,
            \Illuminate\Container\Container,
        ): void) $callback,
    ): void {
        $this->afterResolvingAttributeCallbacks[] = (
            nonnull $value,
            \Illuminate\Container\Container $container,
        ): void ==> {
            if (!\is_object($value)) return;
            $attribute = $container->classAttribute(
                $value,
                \HH\ReifiedGenerics\get_classname<TAttribute>(),
            );
            if ($attribute is nonnull)
                $callback($attribute as TAttribute, $value, $container);
        };
    }

    // A class's attribute, read once per class and attribute.
    private function classAttribute<T as \HH\ClassLikeAttribute>(
        nonnull $object,
        classname<T> $attribute,
    ): ?\HH\ClassLikeAttribute {
        $key = \get_class($object).'#'.(string)$attribute;
        if (!C\contains_key($this->classAttributes, $key)) {
            $this->classAttributes[$key] = (new \ReflectionObject($object))
                ->getAttributeClass(\HH\classname_to_class($attribute));
        }
        return $this->classAttributes[$key];
    }
}
