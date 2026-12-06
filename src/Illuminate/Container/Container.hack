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

// Reified service keys preserve interface types across registration and resolution.
final class Container {
    private dict<string, shape(
        'factory' => (function(\Illuminate\Container\Container): nonnull),
        'shared' => bool,
    )> $bindings = dict[];
    private dict<string, nonnull> $instances = dict[];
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
        unset($this->instances[$key]);
        $this->bindings[$key] =
            shape('factory' => $factory, 'shared' => $shared);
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
        $this->instances[$key] = $value;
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
        $resolved = $this->resolved;
        $globalBeforeResolvingCallbacks = $this->globalBeforeResolvingCallbacks;
        $beforeResolvingCallbacks = $this->beforeResolvingCallbacks;
        $globalResolvingCallbacks = $this->globalResolvingCallbacks;
        $globalAfterResolvingCallbacks = $this->globalAfterResolvingCallbacks;
        $resolvingCallbacks = $this->resolvingCallbacks;
        $afterResolvingCallbacks = $this->afterResolvingCallbacks;
        try {
            $register();
        } catch (\Throwable $failure) {
            $this->bindings = $bindings;
            $this->instances = $instances;
            $this->resolved = $resolved;
            $this->globalBeforeResolvingCallbacks =
                $globalBeforeResolvingCallbacks;
            $this->beforeResolvingCallbacks = $beforeResolvingCallbacks;
            $this->globalResolvingCallbacks = $globalResolvingCallbacks;
            $this->globalAfterResolvingCallbacks =
                $globalAfterResolvingCallbacks;
            $this->resolvingCallbacks = $resolvingCallbacks;
            $this->afterResolvingCallbacks = $afterResolvingCallbacks;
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
