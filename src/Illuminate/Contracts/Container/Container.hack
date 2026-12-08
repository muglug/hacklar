namespace Illuminate\Contracts\Container;

use type Illuminate\Container\{
    BeforeResolutionCallback,
    Container as ServiceContainer,
    RewindableGenerator,
};

/**
 * Laravel's container contract.
 *
 * Services are keyed by type argument rather than by name, and factories
 * receive the concrete container, as Illuminate\Container\Container
 * defines them. PSR-11's ContainerInterface has no Hack counterpart, so
 * get() is declared here.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's container contract. */
interface Container {
    public function get<<<__Enforceable>> reify T as nonnull>(): T;

    public function bound<reify T as nonnull>(): bool;

    public function alias<
        <<__Enforceable>> reify TTarget as nonnull,
        reify TAlias as nonnull,
    >(): void where TTarget as TAlias;

    public function tag<<<__Enforceable>> reify T as nonnull>(
        string $tag,
        string ...$more
    ): void;

    public function tagged(string $tag): RewindableGenerator<nonnull>;

    public function bind<reify T as nonnull>(
        (function(ServiceContainer): T) $factory,
        bool $shared = false,
    ): void;

    public function bindMethod(
        string $method,
        (function(nonnull, ServiceContainer): mixed) $callback,
    ): void;

    public function bindIf<reify T as nonnull>(
        (function(ServiceContainer): T) $factory,
        bool $shared = false,
    ): void;

    public function singleton<reify T as nonnull>(
        (function(ServiceContainer): T) $factory,
    ): void;

    public function singletonIf<reify T as nonnull>(
        (function(ServiceContainer): T) $factory,
    ): void;

    public function scoped<reify T as nonnull>(
        (function(ServiceContainer): T) $factory,
    ): void;

    public function scopedIf<reify T as nonnull>(
        (function(ServiceContainer): T) $factory,
    ): void;

    public function extend<<<__Enforceable>> reify T as nonnull>(
        (function(T, ServiceContainer): T) $extender,
    ): void;

    public function instance<reify T as nonnull>(T $value): void;

    public function addContextualBinding<reify T as nonnull>(
        classname<nonnull> $consumer,
        (function(ServiceContainer): T) $factory,
    ): void;

    public function when<reify TConsumer as nonnull>(
    ): ContextualBindingBuilder<nothing>;

    public function factory<<<__Enforceable>> reify T as nonnull>(
    ): (function(): T);

    public function flush(): void;

    public function make<<<__Enforceable>> reify T as nonnull>(
        dict<string, mixed> $parameters = dict[],
    ): T;

    public function call<T>((function(ServiceContainer): T) $callback): T;

    public function resolved<reify T as nonnull>(): bool;

    public function beforeResolving<reify T as nonnull>(
        BeforeResolutionCallback $callback,
    ): void;

    public function resolving<<<__Enforceable>> reify T as nonnull>(
        (function(T, ServiceContainer): void) $callback,
    ): void;

    public function afterResolving<<<__Enforceable>> reify T as nonnull>(
        (function(T, ServiceContainer): void) $callback,
    ): void;
}
