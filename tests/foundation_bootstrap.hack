namespace Lara\Test;

use type \Illuminate\Foundation\Application;
use type \Illuminate\Foundation\Bootstrap\{BootProviders, RegisterProviders};
use type \Illuminate\Http\{Request, Response};
use type \Illuminate\Support\ServiceProvider;

final class BootstrapSteps {
    public vec<string> $events = vec[];
    public int $attempts = 0;
}

final class ProbeBootstrapper extends \Lara\Bootstrapper {
    <<__Override>>
    public function bootstrap(Application $app): void {
        invariant(
            $app->hasBeenBootstrapped(),
            'Bootstrap marks the application before running a stage',
        );
        $app->service<BootstrapSteps>()->events[] = 'probe';
    }
}

final class BootstrapTestProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $this->app->service<BootstrapSteps>()->events[] = 'register';
        $this->app->boot();
    }

    <<__Override>>
    public function boot(): void {
        $this->app->service<BootstrapSteps>()->events[] = 'boot';
    }
}

final class RetryBootstrapProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $steps = $this->app->service<BootstrapSteps>();
        $steps->attempts++;
        if ($steps->attempts === 1)
            throw new \DomainException('Temporary registration failure');
        $steps->events[] = 'retry register';
    }

    <<__Override>>
    public function boot(): void {
        $this->app->service<BootstrapSteps>()->events[] = 'retry boot';
    }
}

<<__EntryPoint>>
async function foundation_bootstrap_tests(): Awaitable<void> {
    $steps = new BootstrapSteps();
    $app = Application::configure()
        ->withServices(
            $services ==> $services->instance<BootstrapSteps>($steps),
        )
        ->withProviders(vec[BootstrapTestProvider::class])
        ->withProviders(vec[BootstrapTestProvider::class])
        ->withRouting(($routes, $_services) ==> {
            $routes->get(
                '/bootstrapped',
                async $_ ==> new Response(200, 'ready'),
            );
        })
        ->create();
    invariant(
        !$app->hasBeenBootstrapped() && !$app->isBooted(),
        'Building the application leaves bootstrap work pending',
    );
    $app->beforeBootstrapping(ProbeBootstrapper::class, $application ==> {
        $application->service<BootstrapSteps>()->events[] = 'before probe';
    });
    $app->afterBootstrapping(ProbeBootstrapper::class, $application ==> {
        $application->service<BootstrapSteps>()->events[] = 'after probe';
    });
    $app->bootstrapWith(vec[ProbeBootstrapper::class]);
    invariant(
        $app->hasBeenBootstrapped() &&
            !$app->isBooted() &&
            $steps->events === vec['before probe', 'probe', 'after probe'],
        'An explicit stage runs its before and after callbacks in order',
    );
    $app->beforeBootstrapping(RegisterProviders::class, $application ==> {
        invariant(
            $application->getProvider(BootstrapTestProvider::class) is null,
            'Provider is pending at the start of registration',
        );
        $steps->events[] = 'before register';
    });
    $app->afterBootstrapping(RegisterProviders::class, $application ==> {
        invariant(
            $application->getProvider(BootstrapTestProvider::class)
                is nonnull &&
                !$application->isBooted(),
            'The registration stage publishes providers before booting',
        );
        $steps->events[] = 'after register';
    });
    $app->beforeBootstrapping(BootProviders::class, $_application ==> {
        $steps->events[] = 'before boot';
    });
    $app->afterBootstrapping(BootProviders::class, $application ==> {
        invariant(
            $application->isBooted(),
            'The application is booted when the final stage completes',
        );
        $steps->events[] = 'after boot';
    });
    $first = await $app->handle(new Request('GET', '/bootstrapped'));
    $second = await $app->handle(new Request('GET', '/bootstrapped'));
    invariant(
        $first->body === 'ready' &&
            $second->body === 'ready' &&
            $steps->events ===
                vec[
                    'before probe',
                    'probe',
                    'after probe',
                    'before register',
                    'register',
                    'after register',
                    'before boot',
                    'boot',
                    'after boot',
                ],
        'The HTTP path registers and boots configured providers once after any explicit stages',
    );

    $retrySteps = new BootstrapSteps();
    $retryApp = Application::configure()
        ->withServices(
            $services ==> $services->instance<BootstrapSteps>($retrySteps),
        )
        ->withProviders(
            vec[BootstrapTestProvider::class, RetryBootstrapProvider::class],
        )
        ->withRouting(($routes, $_services) ==> {
            $routes->get(
                '/bootstrapped',
                async $_ ==> new Response(200, 'recovered'),
            );
        })
        ->create();
    $failed = await $retryApp->handle(new Request('GET', '/bootstrapped'));
    invariant(
        $failed->status === 500 &&
            $retryApp->hasBeenBootstrapped() &&
            !$retryApp->isBooted() &&
            $retrySteps->events === vec['register'],
        'A failed startup keeps completed registrations and remains eligible for retry',
    );
    $recovered = await $retryApp->handle(new Request('GET', '/bootstrapped'));
    invariant(
        $recovered->body === 'recovered' &&
            $retrySteps->attempts === 2 &&
            $retrySteps->events ===
                vec['register', 'retry register', 'boot', 'retry boot'],
        'A later request retries the failed provider without replaying successful registration',
    );

    $directSteps = new BootstrapSteps();
    $direct = Application::configure()
        ->withServices(
            $services ==> $services->instance<BootstrapSteps>($directSteps),
        )
        ->withProviders(vec[BootstrapTestProvider::class])
        ->create();
    $direct->boot();
    invariant(
        $direct->isBooted() && $directSteps->events === vec['register', 'boot'],
        'Direct boot retains configured provider support in its own application',
    );
    echo "Foundation bootstrap stages and provider recovery passed\n";
}
