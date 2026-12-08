namespace Hacklar\Test;

use namespace HH\Lib\Str;
use type Illuminate\Container\Container;
use type Illuminate\Foundation\Application;
use type Illuminate\Support\ServiceProvider;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Exercise a distinct typed key for the same deferred service. */
interface FirstDeferredAlias {}

/* HAKANA_IGNORE[InterfaceSingleImplementor] Resolve the provider through a second typed key. */
interface SecondDeferredAlias {}

final class DeferredService
    implements FirstDeferredAlias, SecondDeferredAlias {}
final class OtherDeferredService {}

final class DeferredProbe {
    public vec<string> $events = vec[];
    public bool $cycle = true;
    public bool $fail = true;
}

final class EagerDeferredProbeProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $this->app->service<DeferredProbe>()->events[] = 'eager register';
    }

    <<__Override>>
    public function boot(): void {
        $this->app->service<DeferredProbe>()->events[] = 'eager boot';
    }
}

final class DeferredAliasesProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $probe = $this->app->service<DeferredProbe>();
        $probe->events[] = 'deferred register';
        $this->app->withServices($services ==> {
            $services->singletonIf<DeferredService>(
                $_ ==> new DeferredService(),
            );
            $services->singletonIf<FirstDeferredAlias>(
                $container ==> $container->get<DeferredService>(),
            );
            $services->singleton<SecondDeferredAlias>(
                $container ==> $container->get<DeferredService>(),
            );
            invariant(
                $services->get<FirstDeferredAlias>() is DeferredService,
                'The registering provider can resolve its bound alias',
            );
        });
    }

    <<__Override>>
    public function boot(): void {
        $this->app->service<DeferredProbe>()->events[] = 'deferred boot';
    }
}

final class FailingDeferredProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $probe = $this->app->service<DeferredProbe>();
        $probe->events[] = 'failing register';
        $nested = $this->app->service<OtherDeferredService>();
        $this->app->withServices($services ==> {
            $services->alias<DeferredService, FirstDeferredAlias>();
            $services->afterResolving<DeferredService>((
                $_value,
                $_services,
            ) ==> {
                $probe->events[] = 'failing callback';
            });
            $services->extend<DeferredService>(($value, $_services) ==> {
                $probe->events[] = 'failing extender';
                return $value;
            });
            $value = new DeferredService();
            $services->singleton<DeferredService>($_ ==> $value);
            invariant(
                $services->get<DeferredService>() === $value &&
                    $services->get<OtherDeferredService>() === $nested,
                'A provider can resolve bindings added during nested activation',
            );
        });
        if ($probe->fail)
            throw new \DomainException('Deferred registration failed');
    }

    <<__Override>>
    public function boot(): void {
        $this->app->service<DeferredProbe>()->events[] = 'failing boot';
    }
}

final class DependentDeferredProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $probe = $this->app->service<DeferredProbe>();
        $probe->events[] = 'nested register';
        if ($probe->cycle) {
            $this->app->service<DeferredService>();
        }
        $this->app->withServices($services ==> {
            $services->instance<OtherDeferredService>(
                new OtherDeferredService(),
            );
        });
    }

    <<__Override>>
    public function boot(): void {
        $this->app->service<DeferredProbe>()->events[] = 'nested boot';
    }
}

function deferred_aliases_application(DeferredProbe $probe): Application {
    return Application::configure()
        ->withServices($services ==> $services->instance<DeferredProbe>($probe))
        ->withProviders(vec[EagerDeferredProbeProvider::class])
        ->withDeferredProvider(
            DeferredAliasesProvider::class,
            vec[
                DeferredService::class,
                FirstDeferredAlias::class,
                SecondDeferredAlias::class,
            ],
        )
        ->create();
}

function deferred_aliases_before_boot(): void {
    $probe = new DeferredProbe();
    $app = deferred_aliases_application($probe);
    $app->booting($_ ==> {
        $probe->events[] = 'booting';
    });
    $app->withServices($services ==> {
        invariant(
            $services->bound<FirstDeferredAlias>() &&
                $services->has<SecondDeferredAlias>() &&
                !$services->resolved<FirstDeferredAlias>() &&
                $app->getProvider(DeferredAliasesProvider::class) is null &&
                $app->isDeferredService(FirstDeferredAlias::class) &&
                $probe->events === vec[],
            'Checking advertised aliases leaves the provider dormant',
        );
        $first = $services->get<FirstDeferredAlias>();
        invariant(
            $first === $services->make<SecondDeferredAlias>() &&
                $first === $app->service<DeferredService>() &&
                $app->getProvider(DeferredAliasesProvider::class) is nonnull &&
                !$app->isDeferredService(FirstDeferredAlias::class) &&
                !$app->isDeferredService(SecondDeferredAlias::class) &&
                $probe->events === vec['deferred register'],
            'Direct container resolution activates both aliases once',
        );
    });
    $app->boot();
    $app->boot();
    invariant(
        $probe->events ===
            vec[
                'deferred register',
                'eager register',
                'booting',
                'deferred boot',
                'eager boot',
            ],
        'An early activation schedules one boot before the ordinary provider loop',
    );
}

function deferred_aliases_after_boot(): void {
    $probe = new DeferredProbe();
    $app = deferred_aliases_application($probe);
    $app->withServices($services ==> {
        $instance = new DeferredService();
        $factory = new DeferredService();
        $services->instance<FirstDeferredAlias>($instance);
        $services->singleton<SecondDeferredAlias>($_ ==> $factory);
        $app->boot();
        invariant(
            $services->get<FirstDeferredAlias>() === $instance &&
                $probe->events === vec['eager register', 'eager boot'] &&
                $app->isDeferredService(FirstDeferredAlias::class),
            'An explicit instance keeps its deferred provider dormant',
        );
        $second = $services->make<SecondDeferredAlias>();
        $service = $app->service<DeferredService>();
        $app->loadDeferredProvider(FirstDeferredAlias::class);
        $app->loadDeferredProviders();
        invariant(
            $second === $service &&
                $second !== $factory &&
                $services->get<FirstDeferredAlias>() === $instance &&
                $services->get<SecondDeferredAlias>() === $second &&
                $probe->events ===
                    vec[
                        'eager register',
                        'eager boot',
                        'deferred register',
                        'deferred boot',
                    ],
            'Resolving a factory activates its deferred provider before selecting the binding',
        );
    });
}

function deferred_registration_recovery(): void {
    $probe = new DeferredProbe();
    $app = Application::configure()
        ->withServices($services ==> $services->instance<DeferredProbe>($probe))
        ->withDeferredProvider(
            FailingDeferredProvider::class,
            vec[DeferredService::class],
        )
        ->withDeferredProvider(
            DependentDeferredProvider::class,
            vec[OtherDeferredService::class],
        )
        ->create();
    $app->withServices($services ==> {
        try {
            $services->make<DeferredService>();
            invariant_violation('Expected a deferred provider cycle');
        } catch (\HH\InvariantException $failure) {
            invariant(
                Str\contains(
                    $failure->getMessage(),
                    'Circular deferred provider dependency',
                ),
                'The cycle reports the deferred provider already being activated',
            );
        }
        invariant(
            $app->isDeferredService(DeferredService::class) &&
                $app->isDeferredService(OtherDeferredService::class) &&
                $app->getProvider(DependentDeferredProvider::class) is null &&
                $app->getProvider(FailingDeferredProvider::class) is null,
            'Cycle detection preserves both pending providers',
        );
        $probe->cycle = false;
        try {
            $app->service<DeferredService>();
            invariant_violation('Expected a deferred registration failure');
        } catch (\DomainException $failure) {
            invariant(
                $failure->getMessage() === 'Deferred registration failed',
                'The original registration error is surfaced',
            );
        }
        invariant(
            !$services->isAlias<FirstDeferredAlias>() &&
                !$services->resolved<DeferredService>() &&
                !$services->resolved<OtherDeferredService>() &&
                $app->isDeferredService(DeferredService::class) &&
                $app->isDeferredService(OtherDeferredService::class) &&
                $app->getProvider(DependentDeferredProvider::class) is null &&
                $app->getProvider(FailingDeferredProvider::class) is null,
            'Failure removes nested registrations and cached services from the attempt',
        );
        $probe->fail = false;
        $app->loadDeferredProviders();
        invariant(
            !$app->isDeferredService(DeferredService::class) &&
                !$app->isDeferredService(OtherDeferredService::class) &&
                $services->isAlias<FirstDeferredAlias>() &&
                $services->get<FirstDeferredAlias>() ===
                    $app->service<DeferredService>(),
            'Preloading retries and leaves the successfully resolved service available',
        );
    });
    $app->boot();
    invariant(
        $probe->events ===
            vec[
                'failing register',
                'nested register',
                'failing register',
                'nested register',
                'failing extender',
                'failing callback',
                'failing register',
                'nested register',
                'failing extender',
                'failing callback',
                'nested boot',
                'failing boot',
            ],
        'A successful retry boots each provider once after previous failed attempts',
    );
}

function deferred_before_resolution_order(): void {
    $probe = new DeferredProbe();
    $app = deferred_aliases_application($probe);
    $app->withServices($services ==> {
        $services->beforeResolving<SecondDeferredAlias>((
            $type,
            $container,
        ) ==> {
            // Like Laravel, the callback also runs for subtypes such as
            // DeferredService; only requests for the alias are counted.
            if ($type !== nameof SecondDeferredAlias) return;
            invariant(
                $app->getProvider(DeferredAliasesProvider::class) is nonnull &&
                    $container->bound<SecondDeferredAlias>(),
                'Deferred registration runs before the request callback',
            );
            $probe->events[] = 'before';
        });
        $services->get<SecondDeferredAlias>();
        $services->get<SecondDeferredAlias>();
    });
    invariant(
        $probe->events === vec['deferred register', 'before', 'before'],
        'First and cached deferred service requests each fire before callbacks',
    );
}

function deferred_rebinding_activation(): void {
    $probe = new DeferredProbe();
    $app = deferred_aliases_application($probe);
    $app->withServices($services ==> {
        $current = $services->rebinding<SecondDeferredAlias>((
            $_services,
            $_value,
        ) ==> {
            $probe->events[] = 'rebound';
        });
        invariant(
            $current is DeferredService &&
                $probe->events === vec['deferred register'],
            'Registering a rebound listener resolves an advertised deferred binding',
        );
        $services->instance<SecondDeferredAlias>(new DeferredService());
        invariant(
            $probe->events === vec['deferred register', 'rebound'],
            'Replacing the resolved deferred binding notifies its listener once',
        );
    });
}

function deferred_extenders_are_lazy(): void {
    $probe = new DeferredProbe();
    $app = deferred_aliases_application($probe);
    $app->withServices($services ==> {
        $services->extend<SecondDeferredAlias>(($value, $_services) ==> {
            $probe->events[] = 'decorated';
            return $value;
        });
        invariant(
            $app->isDeferredService(SecondDeferredAlias::class) &&
                $probe->events === vec[],
            'Registering an extender leaves the deferred provider dormant',
        );
        $services->get<SecondDeferredAlias>();
        $services->get<SecondDeferredAlias>();
    });
    invariant(
        $probe->events === vec['deferred register', 'decorated'],
        'The deferred factory is decorated before the shared result is cached',
    );
}

function deferred_container_alias(): void {
    $probe = new DeferredProbe();
    $app = deferred_aliases_application($probe);
    $app->withServices($services ==> {
        $services->alias<DeferredService, FirstDeferredAlias>();
        invariant(
            $services->bound<FirstDeferredAlias>() &&
                !$services->resolved<FirstDeferredAlias>() &&
                $probe->events === vec[],
            'An alias exposes a deferred target without activating it',
        );
        $aliased = $services->get<FirstDeferredAlias>();
        invariant(
            $services->isAlias<FirstDeferredAlias>() &&
                $services->resolved<FirstDeferredAlias>() &&
                \spl_object_hash($aliased) ===
                    \spl_object_hash($services->get<DeferredService>()) &&
                $probe->events === vec['deferred register'],
            'Resolving the alias activates its canonical deferred provider once',
        );
    });
}

<<__EntryPoint>>
function deferred_provider_tests(): void {
    deferred_aliases_before_boot();
    deferred_aliases_after_boot();
    deferred_registration_recovery();
    deferred_before_resolution_order();
    deferred_rebinding_activation();
    deferred_extenders_are_lazy();
    deferred_container_alias();
    echo "Deferred provider registration, lifecycle, and recovery passed\n";
}
