namespace Hacklar\Test;

use namespace HH\Lib\{C, Str};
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

final class ContainerTestContextRelay {
    public function __construct(
        public ContainerTestConsumer $nested,
        public ContainerTestService $service,
    ) {}
}

final class ContainerTestContextAliasConsumer {
    public function __construct(public ContainerTestAlias $service) {}
}

/* HAKANA_IGNORE[InterfaceSingleImplementor] The interface hierarchy exercises transitive service aliases. */
interface ContainerTestAlias {
    public function label(): string;
}

interface ContainerTestAliasChild extends ContainerTestAlias {}

final class ContainerTestAliasValue implements ContainerTestAliasChild {
    public function __construct(private string $label) {}

    public function label(): string {
        return $this->label;
    }
}

final class ContainerTestAliasAlternative implements ContainerTestAliasChild {
    public function label(): string {
        return 'alternative';
    }
}

function container_helpers(): void {
    $container = new Container();
    $made = new Ref(0);
    $container->bind<ContainerTestService>($_ ==> {
        $made->value++;
        return new ContainerTestValue('made '.$made->value);
    });
    $container->singleton<ContainerTestAliasValue>(
        $_ ==> new ContainerTestAliasValue('shared'),
    );
    $factory = $container->factory<ContainerTestService>();
    invariant(
        $factory()->label() === 'made 1' && $factory()->label() === 'made 2',
        'factory resolves on every call',
    );
    $container->tag<ContainerTestService>('reports', 'labels');
    $container->tag<ContainerTestAliasValue>('reports');
    $tagged = vec($container->tagged('reports'));
    invariant(
        C\count($tagged) === 2 &&
            $tagged[0] is ContainerTestValue &&
            $tagged[1] is ContainerTestAliasValue &&
            $container->tagged('labels')->count() === 1 &&
            vec($container->tagged('none')) === vec[],
        'tagged resolves every tagged service',
    );
    $bindings = $container->getBindings();
    invariant(
        ($bindings[(string)ContainerTestService::class] ?? null) === false &&
            ($bindings[(string)ContainerTestAliasValue::class] ?? null) ===
                true,
        'getBindings reports whether each binding is shared',
    );
    $container->extend<ContainerTestService>(($service, $_) ==> $service);
    invariant(
        C\count($container->getExtenders<ContainerTestService>()) === 1,
        'getExtenders',
    );
    $container->bindMethod(
        'ContainerTestValue@label',
        ($instance, $_) ==> 'bound '.($instance as ContainerTestValue)->label(),
    );
    invariant(
        $container->hasMethodBinding('ContainerTestValue@label') &&
            !$container->hasMethodBinding('missing') &&
            $container->callMethodBinding(
                'ContainerTestValue@label',
                new ContainerTestValue('x'),
            ) ===
                'bound x',
        'Method bindings run with the instance',
    );
    invariant(!$container->currentEnvironmentIs('local'), 'No resolver');
    $container->resolveEnvironmentUsing(
        $names ==> C\contains($names, 'testing'),
    );
    invariant(
        $container->currentEnvironmentIs('local', 'testing') &&
            !$container->currentEnvironmentIs('production'),
        'currentEnvironmentIs uses the resolver',
    );
    $global = Container::getInstance();
    invariant(
        Container::getInstance() === $global &&
            Container::setInstance($container) === $container &&
            Container::getInstance() === $container &&
            Container::setInstance() is null,
        'The global container can be replaced',
    );
}

<<__EntryPoint>>
function container_tests(): void {
    container_binding_lifetimes();
    container_scoped_lifetimes();
    container_resolution_recovery();
    container_resolution_callbacks();
    container_resolution_callback_failure();
    container_before_resolution_callbacks();
    container_before_resolution_recovery();
    container_rebinding_contract();
    container_rebinding_with_before_callbacks();
    container_extender_lifetimes();
    container_extender_rebounds();
    container_alias_lifetimes();
    container_alias_cycles();
    container_contextual_lifetimes();
    container_contextual_aliases();
    container_contextual_rebound_recovery();
    container_helpers();
    echo "Container registration, resolution and cache lifetimes passed\n";
}

function container_scoped_lifetimes(): void {
    $container = new Container();
    $created = new Ref(0);
    $global = new ContainerTestValue('global');
    $container->singleton<ContainerTestService>($_ ==> $global);
    $container->scopedIf<ContainerTestService>(
        $_ ==> new ContainerTestValue('ignored'),
    );
    $container->scopedIf<ContainerTestAliasValue>($_ ==> {
        $created->value++;
        return new ContainerTestAliasValue((string)$created->value);
    });
    $container->alias<ContainerTestAliasValue, ContainerTestAlias>();

    $first = $container->get<ContainerTestAlias>();
    invariant(
        $first === $container->get<ContainerTestAliasValue>() &&
            $first->label() === '1' &&
            $container->isShared<ContainerTestAliasValue>() &&
            $container->get<ContainerTestService>() === $global,
        'Scoped bindings cache one object and preserve earlier singleton registrations',
    );

    try {
        $container->registerBindings(() ==> {
            $container->scoped<ContainerTestService>(
                $_ ==> new ContainerTestValue('temporary scoped service'),
            );
            $container->forgetScopedInstances();
            throw new \RuntimeException('failed scoped registration');
        });
    } catch (\RuntimeException $error) {
        invariant(
            $error->getMessage() === 'failed scoped registration',
            'The failed registration propagates',
        );
    }
    invariant(
        $container->get<ContainerTestAlias>() === $first,
        'A failed registration restores cached scoped instances',
    );

    $container->forgetScopedInstances();
    invariant(
        $container->resolved<ContainerTestAlias>() &&
            $container->get<ContainerTestAlias>()->label() === '2' &&
            $container->get<ContainerTestService>() === $global,
        'Scope reset retains factories and resolution history and evicts scoped instances only',
    );

    $container->flush();
    $shared = new ContainerTestAliasValue('shared after flush');
    $container->instance<ContainerTestAliasValue>($shared);
    $container->forgetScopedInstances();
    invariant(
        $container->get<ContainerTestAliasValue>() === $shared,
        'Flushing removes the old scope registration',
    );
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
        'ContainerTestService',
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
        'Circular dependency detected',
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

function container_resolution_callbacks(): void {
    $container = new Container();
    $trace = new Ref<vec<string>>(vec[]);
    $container->resolving<ContainerTestService>(($service, $services) ==> {
        $trace->value[] = 'interface '.$service->label();
        invariant(
            $services->get<ContainerTestService>() === $service,
            'The singleton is published before the first callback',
        );
    });
    $container->resolving<ContainerTestValue>(($service, $_) ==> {
        $trace->value[] = 'concrete '.$service->label();
    });
    $container->resolving<ContainerTestService>(($service, $_) ==> {
        $trace->value[] = 'same key '.$service->label();
    });
    $container->resolving<ContainerTestConsumer>(($_value, $_services) ==> {
        invariant_violation('An unrelated typed callback must stay dormant');
    });
    $container->resolvingAny(($service, $services) ==> {
        if ($service is ContainerTestService) {
            $trace->value[] = 'global '.$service->label();
        }
        invariant(
            $services === $container,
            'A global callback receives the resolving container',
        );
    });
    $container->afterResolving<ContainerTestValue>(($service, $_) ==> {
        $trace->value[] = 'after concrete '.$service->label();
    });
    $container->afterResolvingAny(($service, $_) ==> {
        if ($service is ContainerTestService) {
            $trace->value[] = 'after global '.$service->label();
        }
    });
    $service = new ContainerTestValue('fresh');
    $container->singleton<ContainerTestService>($_ ==> {
        $trace->value[] = 'factory';
        return $service;
    });

    $resolved = $container->make<ContainerTestService>();
    $cached = $container->get<ContainerTestService>();
    $override = new ContainerTestValue('override');
    $container->instance<ContainerTestService>($override);
    invariant(
        $resolved === $service &&
            $cached === $service &&
            $container->get<ContainerTestService>() === $override &&
            $trace->value ===
                vec[
                    'factory',
                    'global fresh',
                    'interface fresh',
                    'same key fresh',
                    'concrete fresh',
                    'after global fresh',
                    'after concrete fresh',
                ],
        'Fresh resolution calls each stage for matching types in Laravel order',
    );
    $container->flush();
    $trace->value = vec[];
    $container->singleton<ContainerTestService>($_ ==> $service);
    $container->make<ContainerTestService>();
    invariant(
        C\count($trace->value) === 6,
        'Flushing bindings keeps the container resolution callbacks',
    );
}

function container_resolution_callback_failure(): void {
    $container = new Container();
    $trace = new Ref<vec<string>>(vec[]);
    $fail = new Ref(true);
    $failure = new \DomainException('callback failure');
    $container->resolving<ContainerTestValue>(($value, $_) ==> {
        $trace->value[] = 'resolving '.$value->label();
        if ($fail->value) throw $failure;
    });
    $container->afterResolving<ContainerTestService>(($value, $_) ==> {
        $trace->value[] = 'after '.$value->label();
    });

    $singleton = new ContainerTestValue('singleton');
    $container->singleton<ContainerTestValue>($_ ==> $singleton);
    expect_callback_failure(
        () ==> {
            $container->get<ContainerTestValue>();
        },
        $failure,
    );
    invariant(
        $container->resolved<ContainerTestValue>() &&
            $container->get<ContainerTestValue>() === $singleton &&
            $trace->value === vec['resolving singleton'],
        'A shared result published before a failed callback remains cached',
    );

    $count = new Ref(0);
    $container->bind<ContainerTestService>($_ ==> {
        $count->value++;
        return new ContainerTestValue('transient '.(string)$count->value);
    });
    expect_callback_failure(
        () ==> {
            $container->make<ContainerTestService>();
        },
        $failure,
    );
    invariant(
        !$container->resolved<ContainerTestService>(),
        'A failed transient callback leaves the binding unresolved',
    );
    $fail->value = false;
    $first = $container->make<ContainerTestService>();
    $second = $container->make<ContainerTestService>();
    invariant(
        $container->resolved<ContainerTestService>() &&
            $first !== $second &&
            $trace->value ===
                vec[
                    'resolving singleton',
                    'resolving transient 1',
                    'resolving transient 2',
                    'after transient 2',
                    'resolving transient 3',
                    'after transient 3',
                ],
        'A failed callback unwinds the resolution guard and transient hooks remain repeatable',
    );
}

function container_before_resolution_callbacks(): void {
    $services = new Container();
    $trace = new Ref<vec<string>>(vec[]);
    $services->beforeResolving<ContainerTestService>(($type, $container) ==> {
        invariant(
            (
                (string)$type === (string)(nameof ContainerTestService) ||
                (string)$type === (string)(nameof ContainerTestValue)
            ) &&
                $container === $services,
            'Typed before callbacks receive the requested class handle and container',
        );
        $trace->value[] = 'typed first';
    });
    $services->beforeResolvingAny(($_type, $_container) ==> {
        $trace->value[] = 'global first';
    });
    $services->beforeResolving<ContainerTestService>(($_type, $_container) ==> {
        $trace->value[] = 'typed second';
    });
    $services->beforeResolvingAny(($_type, $_container) ==> {
        $trace->value[] = 'global second';
    });
    $services->beforeResolving<ContainerTestValue>(($_type, $_container) ==> {
        $trace->value[] = 'concrete';
    });
    $services->afterResolving<ContainerTestService>(($_value, $_container) ==> {
        $trace->value[] = 'after';
    });
    $value = new ContainerTestValue('built');
    $services->singleton<ContainerTestService>($_ ==> {
        $trace->value[] = 'factory';
        return $value;
    });
    $built = $services->make<ContainerTestService>();
    invariant(
        $built === $value &&
            $trace->value ===
                vec[
                    'global first',
                    'global second',
                    'typed first',
                    'typed second',
                    'factory',
                    'after',
                ],
        'Before callbacks run global then exact-key before construction and after callbacks',
    );

    $trace->value = vec[];
    $cached = $services->get<ContainerTestService>();
    $services->instance<ContainerTestValue>($value);
    $explicit = $services->get<ContainerTestValue>();
    invariant(
        $cached === $value &&
            $explicit === $value &&
            $trace->value ===
                vec[
                    'global first',
                    'global second',
                    'typed first',
                    'typed second',
                    'global first',
                    'global second',
                    'typed first',
                    'typed second',
                    'concrete',
                ],
        'Every lookup fires before callbacks, including cached and explicit instances, and a type\'s callbacks run for its subtypes',
    );
}

function container_before_resolution_recovery(): void {
    $services = new Container();
    $cycle = new Ref(true);
    $override = new Ref(false);
    $replacement = new ContainerTestValue('replacement');
    $services->beforeResolving<ContainerTestService>(($_type, $container) ==> {
        if ($cycle->value) $container->make<ContainerTestService>();
        if ($override->value) {
            $container->instance<ContainerTestService>($replacement);
        } else {
            $container->singletonIf<ContainerTestService>(
                $_ ==> new ContainerTestValue('seeded'),
            );
        }
    });
    expect_container_failure(
        () ==> {
            $services->get<ContainerTestService>();
        },
        'Circular dependency detected',
    );
    invariant(
        !$services->bound<ContainerTestService>(),
        'A recursive before callback fails before the existing factory lookup',
    );
    $cycle->value = false;
    invariant(
        $services->get<ContainerTestService>()->label() === 'seeded',
        'A before callback can install the initial factory, including after a cycle',
    );
    $override->value = true;
    invariant(
        $services->make<ContainerTestService>() === $replacement,
        'A before callback can replace an instance before the cache is read',
    );
}

function container_rebinding_contract(): void {
    $container = new Container();
    $observed = new Ref<vec<ContainerTestService>>(vec[]);
    $empty = $container->rebinding<ContainerTestService>((
        $services,
        $value,
    ) ==> {
        invariant(
            $services === $container,
            'A rebound callback receives the live container',
        );
        $observed->value[] = $value;
    });
    invariant($empty is null, 'A listener on an unbound key returns null');

    $container->bind<ContainerTestService>(
        $_ ==> new ContainerTestValue('first'),
    );
    invariant($observed->value === vec[], 'An unresolved factory stays lazy');
    $initial = $container->make<ContainerTestService>();
    $target = new ContainerTestConsumer($initial);
    $returned = $container->refresh<ContainerTestService>($value ==> {
        $target->service = $value;
        $observed->value[] = $value;
    });
    invariant(
        $returned is nonnull &&
            $returned->label() === 'first' &&
            $target->service === $initial &&
            $observed->value === vec[],
        'Refresh returns the current service and begins updating on the next rebound',
    );

    $built = new Ref(0);
    $container->bind<ContainerTestService>($_ ==> {
        $built->value++;
        return new ContainerTestValue('replacement');
    });
    invariant(
        $built->value === 1 &&
            C\count($observed->value) === 2 &&
            C\every($observed->value, $value ==> $value === $target->service),
        'Rebinding resolves a replacement once and both listeners receive that value',
    );
    $override = new ContainerTestValue('explicit');
    $container->instance<ContainerTestService>($override);
    invariant(
        $built->value === 1 && $target->service === $override,
        'Replacing a bound value with an instance notifies the same listeners',
    );
    $container->forgetInstance<ContainerTestService>();
    invariant(
        $container->make<ContainerTestService>()->label() === 'replacement' &&
            $built->value === 2 &&
            C\count($observed->value) === 4,
        'Forgetting an instance restores the factory without publishing a rebound',
    );

    $container->flush();
    $container->bind<ContainerTestService>(
        $_ ==> new ContainerTestValue('lazy'),
    );
    $container->instance<ContainerTestService>($override);
    invariant(
        C\count($observed->value) === 6 && $target->service === $override,
        'A previously bound but unresolved factory can be replaced and notify its listeners',
    );
}

function container_rebinding_with_before_callbacks(): void {
    $container = new Container();
    $initial = new ContainerTestValue('initial');
    $container->instance<ContainerTestService>($initial);
    $observed = new Ref<vec<string>>(vec[]);
    $retry = new Ref(false);
    $returned = $container->rebinding<ContainerTestService>((
        $services,
        $value,
    ) ==> {
        if ($retry->value) $services->instance<ContainerTestService>($initial);
        $observed->value[] = $value->label();
    });
    invariant(
        $returned is nonnull && $returned === $initial,
        'Rebinding returns the existing shared value',
    );
    $container->beforeResolving<ContainerTestService>(($_type, $services) ==> {
        $services->instance<ContainerTestService>(
            new ContainerTestValue('hook'),
        );
    });
    invariant(
        $container->make<ContainerTestService>()->label() === 'hook' &&
            $observed->value === vec['hook'],
        'An instance installed by a before hook notifies once after lookup',
    );

    $retry->value = true;
    expect_container_failure(
        () ==> {
            $container->instance<ContainerTestService>($initial);
        },
        'Cannot replace a service during rebound callbacks',
    );
    $retry->value = false;
    invariant(
        $container->get<ContainerTestService>()->label() === 'hook' &&
            $observed->value === vec['hook', 'hook'],
        'Same-key callback mutations fail before overwriting and release the guard',
    );
}

function container_extender_lifetimes(): void {
    $container = new Container();
    $trace = new Ref<vec<string>>(vec[]);
    $container->extend<ContainerTestService>(($value, $services) ==> {
        invariant(
            \spl_object_hash($services) === \spl_object_hash($container),
            'An extender receives the live container',
        );
        return new ContainerTestValue('first '.$value->label());
    });
    $container->extend<ContainerTestService>(
        ($value, $_) ==> new ContainerTestValue('second '.$value->label()),
    );
    invariant(
        !$container->bound<ContainerTestService>(),
        'Registering an extender leaves an unbound key unresolved',
    );
    $container->singleton<ContainerTestService>(
        $_ ==> new ContainerTestValue('factory'),
    );
    $container->resolving<ContainerTestService>(($value, $_) ==> {
        $trace->value[] = $value->label();
    });
    $fresh = $container->get<ContainerTestService>();
    invariant(
        $fresh->label() === 'second first factory' &&
            $trace->value === vec['second first factory'],
        'Ordered extenders finish before resolving callbacks observe the result',
    );

    $observed = new Ref<?ContainerTestService>(null);
    $existing = $container->rebinding<ContainerTestService>(($_, $value) ==> {
        $observed->value = $value;
    });
    invariant(
        $existing is nonnull &&
            \spl_object_hash($existing) === \spl_object_hash($fresh),
        'Rebinding registration receives the already decorated singleton',
    );
    $container->extend<ContainerTestService>(
        ($value, $_) ==> new ContainerTestValue('cached '.$value->label()),
    );
    $cached = $container->get<ContainerTestService>();
    invariant(
        $cached->label() === 'cached second first factory' &&
            \spl_object_hash($cached) ===
                \spl_object_hash($observed->value as nonnull) &&
            $trace->value === vec['second first factory'],
        'Extending a cached singleton updates its rebound listeners without rebuilding',
    );

    $explicit = new ContainerTestValue('explicit');
    $container->instance<ContainerTestService>($explicit);
    invariant(
        \spl_object_hash($container->get<ContainerTestService>()) ===
            \spl_object_hash($explicit),
        'An explicit replacement bypasses the queued factory extenders',
    );
    $container->singleton<ContainerTestService>(
        $_ ==> new ContainerTestValue('replacement'),
    );
    $replaced = $container->get<ContainerTestService>();
    invariant(
        $replaced->label() === 'second first replacement' &&
            \spl_object_hash($replaced) ===
                \spl_object_hash($observed->value as nonnull),
        'New factories retain queued extenders and discard cached-only decorations',
    );
    $container->forgetExtenders<ContainerTestService>();
    invariant(
        \spl_object_hash($replaced) ===
            \spl_object_hash($container->get<ContainerTestService>()),
        'Forgetting extenders keeps the currently decorated instance',
    );
    $container->forgetInstance<ContainerTestService>();
    invariant(
        $container->get<ContainerTestService>()->label() === 'replacement',
        'After eviction a factory runs without forgotten extenders',
    );
}

function container_extender_rebounds(): void {
    $container = new Container();
    $built = new Ref(0);
    $container->bind<ContainerTestService>($_ ==> {
        $built->value++;
        return new ContainerTestValue('transient');
    });
    $observed = new Ref<vec<string>>(vec[]);
    $previous = $container->rebinding<ContainerTestService>(($_, $value) ==> {
        $observed->value[] = $value->label();
    });
    invariant(
        $previous is nonnull && $previous->label() === 'transient',
        'Rebinding registers against the current transient value',
    );
    $container->extend<ContainerTestService>(
        ($value, $_) ==> new ContainerTestValue('decorated '.$value->label()),
    );
    invariant(
        $built->value === 2 && $observed->value === vec['decorated transient'],
        'Extending a resolved transient publishes one freshly decorated rebound',
    );

    $container->flush();
    $cached = new ContainerTestValue('new');
    $container->singleton<ContainerTestService>($_ ==> $cached);
    $decorated = $container->make<ContainerTestService>();
    invariant(
        $decorated->label() === 'decorated new',
        'Flushing bindings retains registered extenders',
    );
    expect_container_failure(
        () ==> {
            $container->extend<ContainerTestService>(($value, $services) ==> {
                $services->extend<ContainerTestService>(
                    ($inner, $_) ==> $inner,
                );
                return $value;
            });
        },
        'Cannot extend a service during resolution',
    );
    invariant(
        \spl_object_hash($container->get<ContainerTestService>()) ===
            \spl_object_hash($decorated) &&
            $observed->value === vec['decorated transient'],
        'A recursive cached decoration preserves the published value',
    );

    $container->extend<ContainerTestService>(
        ($value, $_) ==> new ContainerTestValue('recovered '.$value->label()),
    );
    invariant(
        $observed->value ===
            vec['decorated transient', 'recovered decorated new'],
        'A successful retry can update the cache and publish its rebound',
    );

    $extendBeforeLookup = new Ref(true);
    $container->beforeResolving<ContainerTestService>(($_type, $services) ==> {
        if (!$extendBeforeLookup->value) return;
        $extendBeforeLookup->value = false;
        $services->extend<ContainerTestService>(
            ($value, $_) ==> new ContainerTestValue('before '.$value->label()),
        );
    });
    invariant(
        $container->get<ContainerTestService>()->label() ===
            'before recovered decorated new' &&
            $observed->value ===
                vec[
                    'decorated transient',
                    'recovered decorated new',
                    'before recovered decorated new',
                ],
        'A before hook can decorate a cached value and publish one rebound',
    );
}

function container_alias_lifetimes(): void {
    $services = new Container();
    $services->alias<ContainerTestAliasChild, ContainerTestAlias>();
    $services->alias<ContainerTestAliasValue, ContainerTestAliasChild>();
    invariant(
        $services->isAlias<ContainerTestAlias>() &&
            $services->has<ContainerTestAlias>() &&
            !$services->bound<ContainerTestAliasValue>() &&
            !$services->resolved<ContainerTestAlias>() &&
            (string)$services->getAlias<ContainerTestAlias>() ===
                (string)(nameof ContainerTestAliasValue),
        'An advertised alias chain points to one canonical service key',
    );

    $trace = new Ref<vec<string>>(vec[]);
    $services->beforeResolving<ContainerTestAlias>(($type, $_container) ==> {
        invariant(
            (string)$type === (string)(nameof ContainerTestAliasValue),
            'Before callbacks receive the canonical class under an alias',
        );
        $trace->value[] = 'before';
    });
    $services->afterResolving<ContainerTestAlias>(($value, $_services) ==> {
        $trace->value[] = 'after '.$value->label();
    });
    $services->extend<ContainerTestAlias>(
        ($value, $_services) ==>
            new ContainerTestAliasValue('extended '.$value->label()),
    );
    $rebound = new Ref<?ContainerTestAlias>(null);
    $unbound = $services->rebinding<ContainerTestAlias>((
        $_container,
        $value,
    ) ==> {
        $rebound->value = $value;
    });
    invariant(
        $unbound is null,
        'Listening through an alias leaves an unbound target unresolved',
    );
    $services->singleton<ContainerTestAliasValue>($_ ==> {
        $trace->value[] = 'factory';
        return new ContainerTestAliasValue('original');
    });
    $first = $services->make<ContainerTestAlias>();
    $second = $services->get<ContainerTestAliasChild>();
    invariant(
        $services->resolved<ContainerTestAlias>() &&
            $services->resolved<ContainerTestAliasValue>() &&
            \spl_object_hash($first) === \spl_object_hash($second) &&
            $trace->value ===
                vec['before', 'factory', 'after extended original', 'before'],
        'Alias lookups share one cache, callback cycle, and decorated instance',
    );

    expect_container_failure(
        () ==> {
            $services->extend<ContainerTestAlias>(
                ($_value, $_services) ==> new ContainerTestAliasAlternative(),
            );
        },
        'must return the aliased type',
    );
    invariant(
        \spl_object_hash($services->get<ContainerTestAliasValue>()) ===
            \spl_object_hash($first),
        'An incompatible cached decoration preserves the canonical instance',
    );

    $services->singleton<ContainerTestAliasValue>(
        $_ ==> new ContainerTestAliasValue('replacement'),
    );
    $replacement = $services->get<ContainerTestAlias>();
    invariant(
        $replacement->label() === 'extended replacement' &&
            \spl_object_hash($replacement) ===
                \spl_object_hash($rebound->value as nonnull),
        'A rebound through the canonical key notifies listeners installed through aliases',
    );
    $services->forgetExtenders<ContainerTestAlias>();
    $services->forgetInstance<ContainerTestAliasValue>();
    invariant(
        $services->get<ContainerTestAlias>()->label() === 'replacement',
        'Removing extenders through an alias affects the canonical factory',
    );

    $services->bind<ContainerTestAliasChild>(
        $_ ==> new ContainerTestAliasAlternative(),
    );
    invariant(
        !$services->isAlias<ContainerTestAliasChild>() &&
            $services->isAlias<ContainerTestAlias>() &&
            $services->get<ContainerTestAlias>()->label() === 'alternative' &&
            $services->get<ContainerTestAliasValue>()->label() ===
                'replacement',
        'An explicit binding replaces its alias and redirects chains through that slot',
    );
    $direct = new ContainerTestAliasAlternative();
    $services->instance<ContainerTestAlias>($direct);
    invariant(
        !$services->isAlias<ContainerTestAlias>() &&
            \spl_object_hash($services->get<ContainerTestAlias>()) ===
                \spl_object_hash($direct),
        'An explicit instance occupies its original alias key',
    );

    $services->alias<ContainerTestAliasValue, ContainerTestAlias>();
    $services->flush();
    invariant(
        !$services->isAlias<ContainerTestAlias>() &&
            !$services->bound<ContainerTestAlias>(),
        'Flushing the container clears its alias graph',
    );
}

function container_alias_cycles(): void {
    $services = new Container();
    $services->alias<ContainerTestAliasValue, ContainerTestAlias>();
    try {
        $services->alias<ContainerTestAlias, ContainerTestAlias>();
        invariant_violation('A self-alias must fail');
    } catch (\LogicException $failure) {
        invariant(
            Str\contains($failure->getMessage(), 'is aliased to itself'),
            'A circular alias is rejected before changing the graph',
        );
    }
    $services->bind<ContainerTestAliasValue>($container ==> {
        $container->get<ContainerTestAlias>();
        return new ContainerTestAliasValue('unreachable');
    });
    expect_container_failure(
        () ==> {
            $services->get<ContainerTestAlias>();
        },
        'Circular dependency detected',
    );
    $services->singleton<ContainerTestAliasValue>(
        $_ ==> new ContainerTestAliasValue('recovered'),
    );
    invariant(
        $services->get<ContainerTestAlias>()->label() === 'recovered',
        'The original alias still reaches its canonical key after cycle failures',
    );
}

function container_contextual_lifetimes(): void {
    $container = new Container();
    $observed = new Ref<vec<string>>(vec[]);
    $container->scoped<ContainerTestService>(
        $_ ==> new ContainerTestValue('ordinary'),
    );
    $container->extend<ContainerTestService>(
        ($value, $_) ==> new ContainerTestValue($value->label().' decorated'),
    );
    $container->afterResolving<ContainerTestService>(($service, $_) ==> {
        $observed->value[] = $service->label();
    });
    $container->bind<ContainerTestConsumer>(
        $services ==>
            new ContainerTestConsumer($services->get<ContainerTestService>()),
    );
    $container->bind<ContainerTestContextRelay>(
        $services ==> new ContainerTestContextRelay(
            $services->get<ContainerTestConsumer>(),
            $services->get<ContainerTestService>(),
        ),
    );
    $container->when<ContainerTestContextRelay>()
        ->needs<ContainerTestService>()
        ->give($_ ==> new ContainerTestValue('relay'));
    $ordinary = $container->get<ContainerTestService>();
    $relay = $container->get<ContainerTestContextRelay>();
    $nextRelay = $container->get<ContainerTestContextRelay>();
    invariant(
        $relay->nested->service === $ordinary &&
            $relay->service !== $nextRelay->service &&
            $relay->service->label() === 'relay decorated' &&
            $observed->value ===
                vec['ordinary decorated', 'relay decorated', 'relay decorated'],
        'Contextual builds affect their immediate consumer and fire the resolution hooks',
    );
    $container->forgetScopedInstances();
    $nextOrdinary = $container->get<ContainerTestService>();
    invariant(
        $nextOrdinary !== $ordinary &&
            $container->get<ContainerTestContextRelay>()->nested->service ===
                $nextOrdinary,
        'Contextual resolution does not displace the ordinary scoped instance',
    );

    $isolated = new Container();
    $isolated->bind<ContainerTestConsumer>(
        $services ==>
            new ContainerTestConsumer($services->get<ContainerTestService>()),
    );
    $isolated->when<ContainerTestConsumer>()
        ->needs<ContainerTestService>()
        ->give($_ ==> new ContainerTestValue('context only'));
    invariant(
        $isolated->get<ContainerTestConsumer>()->service->label() ===
            'context only' &&
            !$isolated->resolved<ContainerTestService>() &&
            !$isolated->bound<ContainerTestService>(),
        'A contextual factory can supply an unbound dependency for one consumer',
    );
}

function container_contextual_aliases(): void {
    $container = new Container();
    $container->singleton<ContainerTestAliasChild>(
        $_ ==> new ContainerTestAliasValue('default'),
    );
    $container->alias<ContainerTestAliasChild, ContainerTestAlias>();
    $container->singleton<ContainerTestAliasAlternative>(
        $_ ==> new ContainerTestAliasAlternative(),
    );
    $container->bind<ContainerTestContextAliasConsumer>(
        $services ==> new ContainerTestContextAliasConsumer(
            $services->get<ContainerTestAlias>(),
        ),
    );
    $ordinary = $container->get<ContainerTestAlias>();
    $container->when<ContainerTestContextAliasConsumer>()
        ->needs<ContainerTestAliasChild>()
        ->giveService<ContainerTestAliasAlternative>();
    $consumer = $container->get<ContainerTestContextAliasConsumer>();
    invariant(
        $consumer->service ===
            $container->get<ContainerTestAliasAlternative>() &&
            $container->get<ContainerTestAliasChild>() === $ordinary,
        'Contextual concrete services keep their own lifetime across aliases',
    );
}

function container_contextual_rebound_recovery(): void {
    $container = new Container();
    $container->instance<ContainerTestService>(
        new ContainerTestValue('initial'),
    );
    $container->bind<ContainerTestConsumer>(
        $services ==>
            new ContainerTestConsumer($services->get<ContainerTestService>()),
    );
    $container->when<ContainerTestConsumer>()
        ->needs<ContainerTestService>()
        ->give($_ ==> new ContainerTestValue('context'));
    $rebound = new Ref<vec<string>>(vec[]);
    $installed = $container->rebinding<ContainerTestService>(($_, $value) ==> {
        $rebound->value[] = $value->label();
    });
    invariant(
        $installed?->label() === 'initial',
        'Rebinding starts from the ordinary service',
    );
    $hookCalls = new Ref(0);
    $container->beforeResolving<ContainerTestService>(($_, $services) ==> {
        $hookCalls->value++;
        if ($hookCalls->value === 1)
            $services->instance<ContainerTestService>(
                new ContainerTestValue('replacement'),
            );
    });
    invariant(
        $container->get<ContainerTestConsumer>()->service->label() ===
            'context' &&
            $hookCalls->value === 1 &&
            $rebound->value === vec['replacement'],
        'A rebound triggered during a contextual lookup still delivers the ordinary binding',
    );
    $failure = new \DomainException('context registration failed');
    expect_callback_failure(
        () ==> $container->registerBindings(() ==> {
            $container->when<ContainerTestConsumer>()
                ->needs<ContainerTestService>()
                ->give($_ ==> new ContainerTestValue('changed'));
            throw $failure;
        }),
        $failure,
    );
    invariant(
        $container->get<ContainerTestConsumer>()->service->label() ===
            'context',
        'Failed registrations restore contextual factories',
    );
    $container->when<ContainerTestConsumer>()
        ->needs<ContainerTestService>()
        ->give($_ ==> {
            throw $failure;
        });
    expect_callback_failure(
        () ==> {
            $container->get<ContainerTestConsumer>();
        },
        $failure,
    );
    invariant(
        $container->get<ContainerTestService>()->label() === 'replacement',
        'Throwing factories unwind the active consumer and resolution guard',
    );
    $container->flush();
    $container->singleton<ContainerTestService>(
        $_ ==> new ContainerTestValue('after flush'),
    );
    $container->bind<ContainerTestConsumer>(
        $services ==>
            new ContainerTestConsumer($services->get<ContainerTestService>()),
    );
    invariant(
        $container->get<ContainerTestConsumer>()->service->label() ===
            'after flush',
        'Flushing removes contextual factories',
    );
}

function expect_callback_failure(
    (function(): void) $operation,
    \DomainException $failure,
): void {
    try {
        $operation();
    } catch (\DomainException $observed) {
        invariant(
            $observed === $failure,
            'Resolution preserves callback failure identity',
        );
        return;
    }
    invariant_violation('Expected the resolution callback to fail');
}

function expect_container_failure(
    (function(): void) $operation,
    string $message,
): void {
    try {
        $operation();
    } catch (\Exception $failure) {
        invariant(
            Str\contains($failure->getMessage(), $message),
            'Unexpected container error',
        );
        return;
    }
    invariant_violation('Expected a container error containing %s', $message);
}
