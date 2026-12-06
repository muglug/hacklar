namespace Lara\Test;

use namespace HH\Lib\Str;
use type HH\Lib\Ref;
use type Illuminate\Container\Container;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Verify runtime resolution of an interface key. */
interface ContainerTestService {
    public function label(): string;
}

final class ContainerTestValue implements ContainerTestService {
    public function __construct(private string $label) {}

    public function label(): string {
        return $this->label;
    }
}

final class ContainerTestConsumer {
    public function __construct(public ContainerTestService $service) {}
}

<<__EntryPoint>>
function container_tests(): void {
    container_binding_lifetimes();
    container_resolution_recovery();
    echo "Container registration, resolution and cache lifetimes passed\n";
}

function container_binding_lifetimes(): void {
    $container = new Container();
    invariant(
        !$container->bound<ContainerTestService>() &&
            !$container->has<ContainerTestService>() &&
            !$container->resolved<ContainerTestService>() &&
            !$container->isShared<ContainerTestService>(),
        'An empty container reports absent service state',
    );
    $count = new Ref(0);
    $container->bindIf<ContainerTestService>(
        $_ ==> {
            $count->value++;
            return new ContainerTestValue('factory '.(string)$count->value);
        },
        true,
    );
    $container->singletonIf<ContainerTestService>(
        $_ ==> new ContainerTestValue('ignored'),
    );
    invariant(
        $container->has<ContainerTestService>() &&
            !$container->resolved<ContainerTestService>() &&
            $container->isShared<ContainerTestService>() &&
            $count->value === 0,
        'Conditional shared bindings preserve the first factory and resolve lazily',
    );
    $first = $container->make<ContainerTestService>();
    $cached = $container->get<ContainerTestService>();
    invariant(
        $first->label() === 'factory 1' &&
            \spl_object_hash($first) === \spl_object_hash($cached) &&
            $container->resolved<ContainerTestService>(),
        'Get and make share the cached typed interface result',
    );

    $override = new ContainerTestValue('override');
    $container->instance<ContainerTestService>($override);
    invariant(
        \spl_object_hash($container->make<ContainerTestService>()) ===
            \spl_object_hash($override) &&
            $count->value === 1,
        'A registered instance shadows the existing factory',
    );
    $container->forgetInstance<ContainerTestService>();
    invariant(
        $container->bound<ContainerTestService>() &&
            $container->resolved<ContainerTestService>() &&
            $container->make<ContainerTestService>()->label() === 'factory 2',
        'Forgetting a shadow preserves the factory and resolution history',
    );
    $container->forgetInstances();
    invariant(
        $container->make<ContainerTestService>()->label() === 'factory 3' &&
            $container->isShared<ContainerTestService>(),
        'Clearing all instances preserves shared factories',
    );

    $container->bind<ContainerTestService>($_ ==> {
        $count->value++;
        return new ContainerTestValue('transient '.(string)$count->value);
    });
    invariant(
        $container->resolved<ContainerTestService>() &&
            !$container->isShared<ContainerTestService>() &&
            $count->value === 3,
        'Rebinding invalidates the cached instance and preserves resolution history',
    );
    $container->instance<ContainerTestService>($override);
    invariant(
        $container->isShared<ContainerTestService>(),
        'A direct instance shares the transient service for its lifetime',
    );
    $container->forgetInstance<ContainerTestService>();
    invariant(
        !$container->isShared<ContainerTestService>() &&
            $container->make<ContainerTestService>()->label() ===
                'transient 4' &&
            $container->make<ContainerTestService>()->label() === 'transient 5',
        'Forgetting a transient override restores fresh factory results',
    );

    $container->instance<ContainerTestConsumer>(
        new ContainerTestConsumer($first),
    );
    $container->bindIf<ContainerTestConsumer>(
        $_ ==> new ContainerTestConsumer($override),
    );
    invariant(
        $container->resolved<ContainerTestConsumer>() &&
            $container->make<ContainerTestConsumer>()->service->label() ===
                'factory 1',
        'A direct instance counts as resolved and prevents a conditional binding',
    );
    $container->forgetInstances();
    invariant(
        !$container->has<ContainerTestConsumer>() &&
            !$container->resolved<ContainerTestConsumer>() &&
            $container->bound<ContainerTestService>() &&
            $container->resolved<ContainerTestService>(),
        'Clearing the instance cache retains factory bindings and removes instance-only services',
    );
    $container->flush();
    invariant(
        !$container->bound<ContainerTestService>() &&
            !$container->resolved<ContainerTestService>(),
        'Flush clears bindings and resolution history',
    );
    expect_container_failure(
        () ==> {
            $container->get<ContainerTestService>();
        },
        'Unknown service',
    );
    $container->singletonIf<ContainerTestService>(
        $_ ==> new ContainerTestValue('restarted'),
    );
    invariant(
        $container->get<ContainerTestService>()->label() === 'restarted',
        'The same container can register and resolve services after flushing',
    );
}

function container_resolution_recovery(): void {
    $container = new Container();
    $container->bind<ContainerTestService>(
        $c ==> $c->make<ContainerTestConsumer>()->service,
    );
    $container->bind<ContainerTestConsumer>(
        $c ==> new ContainerTestConsumer($c->make<ContainerTestService>()),
    );
    expect_container_failure(
        () ==> {
            $container->make<ContainerTestService>();
        },
        'Circular service dependency',
    );
    invariant(
        !$container->resolved<ContainerTestService>() &&
            !$container->resolved<ContainerTestConsumer>(),
        'Circular dependencies leave unresolved services available for retry',
    );
    $container->singleton<ContainerTestConsumer>(
        $_ ==> new ContainerTestConsumer(new ContainerTestValue('recovered')),
    );
    invariant(
        $container->make<ContainerTestService>()->label() === 'recovered' &&
            $container->resolved<ContainerTestConsumer>(),
        'Breaking a dependency cycle allows the original factory to succeed',
    );

    $attempts = new Ref(0);
    $container->singleton<ContainerTestValue>($c ==> {
        $attempts->value++;
        if ($attempts->value === 1) $c->flush();
        return new ContainerTestValue('stable');
    });
    expect_container_failure(
        () ==> {
            $container->make<ContainerTestValue>();
        },
        'Cannot flush the container during resolution',
    );
    invariant(
        !$container->resolved<ContainerTestValue>() &&
            $container->has<ContainerTestService>() &&
            $container->make<ContainerTestValue>()->label() === 'stable',
        'A failed flush leaves the container and the active factory recoverable',
    );
}

function expect_container_failure(
    (function(): void) $operation,
    string $message,
): void {
    try {
        $operation();
    } catch (\HH\InvariantException $failure) {
        invariant(
            Str\contains($failure->getMessage(), $message),
            'Unexpected container error',
        );
        return;
    }
    invariant_violation('Expected a container error containing %s', $message);
}
