namespace Illuminate\Container;

use namespace HH\Lib\C;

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

    public function __construct(
        private ?(function(string): void) $loadDeferred = null,
        private ?(function(string): bool) $hasDeferred = null,
    ) {}

    private static function key<reify T as nonnull>(): string {
        return (string)\HH\ReifiedGenerics\get_classname<T>();
    }

    public function bound<reify T as nonnull>(): bool {
        $key = self::key<T>();
        if (
            C\contains_key($this->bindings, $key) ||
            C\contains_key($this->instances, $key)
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
        $key = self::key<T>();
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
        $this->bindings[$key] =
            shape('factory' => $factory, 'shared' => $shared);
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
        $this->instances[$key] = $value;
        if ($notify) $this->rebound($key);
    }

    public function extend<<<__Enforceable>> reify T as nonnull>(
        (function(T, \Illuminate\Container\Container): T) $extender,
    ): void {
        $key = self::key<T>();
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
                $this->instances[$key] = $extender($instance as T, $this);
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
        unset($this->extenders[self::key<T>()]);
    }

    public function rebinding<<<__Enforceable>> reify T as nonnull>(
        (function(\Illuminate\Container\Container, T): void) $callback,
    ): ?T {
        $key = self::key<T>();
        $this->reboundRegistrations[$key] ??= shape(
            'resolve' => (
                \Illuminate\Container\Container $container,
            ): nonnull ==> $container->make<T>(),
            'callbacks' => vec[],
        );
        $this->reboundRegistrations[$key]['callbacks'][] = (
            \Illuminate\Container\Container $container,
            nonnull $value,
        ): void ==> {
            $callback($container, $value as T);
        };

        return $this->bound<T>() ? $this->make<T>() : null;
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

    private function rebound(string $key): void {
        $registration = $this->reboundRegistrations[$key] ?? null;
        if ($registration is null) return;
        $callbacks = $registration['callbacks'];
        if (C\contains_key($this->reboundPending, $key)) {
            $this->reboundPending[$key] ??= $callbacks;
            return;
        }

        $this->reboundPending[$key] = $callbacks;
        try {
            $value = ($registration['resolve'])($this);
            $this->fireReboundCallbacks($key, $callbacks, $value);
        } finally {
            unset($this->reboundPending[$key]);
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
        $key = self::key<T>();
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
        $key = self::key<T>();
        $this->resolvingCallbacks[$key] ??= vec[];
        $this->resolvingCallbacks[$key][] = self::forService<T>($callback);
    }

    public function afterResolving<<<__Enforceable>> reify T as nonnull>(
        (function(T, \Illuminate\Container\Container): void) $callback,
    ): void {
        $key = self::key<T>();
        $this->afterResolvingCallbacks[$key] ??= vec[];
        $this->afterResolvingCallbacks[$key][] = self::forService<T>($callback);
    }

    public function resolvingAny(ResolutionCallback $callback): void {
        $this->globalResolvingCallbacks[] = $callback;
    }

    public function afterResolvingAny(ResolutionCallback $callback): void {
        $this->globalAfterResolvingCallbacks[] = $callback;
    }

    private static function forService<<<__Enforceable>> reify T as nonnull>(
        (function(T, \Illuminate\Container\Container): void) $callback,
    ): ResolutionCallback {
        return (
            nonnull $value,
            \Illuminate\Container\Container $container,
        ): void ==> {
            if ($value is T) $callback($value, $container);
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
        $type = \HH\ReifiedGenerics\get_classname<T>();
        $key = (string)$type;
        if (C\contains_key($this->reboundPending, $key)) {
            return $this->resolve<T>($type, $key);
        }

        $this->reboundPending[$key] = null;
        try {
            $value = $this->resolve<T>($type, $key);
            $callbacks = $this->reboundPending[$key];
            if ($callbacks is nonnull) {
                $this->fireReboundCallbacks($key, $callbacks, $value);
            }
            return $value;
        } finally {
            unset($this->reboundPending[$key]);
        }
    }

    private function resolve<<<__Enforceable>> reify T as nonnull>(
        classname<T> $type,
        string $key,
    ): T {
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
        }

        $this->fireBeforeResolutionCallbacks($type, $key);
        $existing = $this->instances[$key] ?? null;
        if ($existing is nonnull) return $existing as T;
        $binding = $this->bindings[$key] ?? null;
        invariant($binding is nonnull, 'Unknown service %s', $key);
        invariant(
            !C\contains_key($this->resolving, $key),
            'Circular service dependency %s',
            $key,
        );
        $this->resolving[] = $key;
        try {
            $value = ($binding['factory'])($this) as T;
            foreach ($this->extenders[$key] ?? vec[] as $extender) {
                $value = $extender($value, $this) as T;
            }
            if ($binding['shared']) $this->instances[$key] = $value;
            $this->fireResolutionCallbacks($value);
            $this->resolved[] = $key;
            return $value;
        } finally {
            unset($this->resolving[$key]);
        }
    }

    // Restore container registrations if a deferred provider fails partway through.
    public function registerBindings((function(): void) $register): void {
        $bindings = $this->bindings;
        $instances = $this->instances;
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

    public function flush(): void {
        invariant(
            C\is_empty($this->resolving),
            'Cannot flush the container during resolution',
        );
        $this->bindings = dict[];
        $this->forgetInstances();
        $this->resolved = keyset[];
    }
}
