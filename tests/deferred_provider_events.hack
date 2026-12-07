namespace Hacklar\Test;

use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\Events\CommandStarting;
use type Illuminate\Contracts\Console\Kernel as ConsoleKernel;
use type Illuminate\Contracts\Http\Kernel as HttpKernel;
use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Http\Events\RequestHandled;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Support\ServiceProvider;
use type Hacklar\{EventDecision, HttpLifecycleEvents};

final class ProviderEventTrace {
    public vec<string> $steps = vec[];
    public bool $failBoot = false;
    public bool $veto = false;
    public Dispatcher<ProviderSignal> $signals;

    public function __construct() {
        $this->signals = new Dispatcher<ProviderSignal>();
    }
}

interface ProviderSignal {}

final class EagerProviderSignal implements ProviderSignal {}
final class ExplicitProviderSignal implements ProviderSignal {}

abstract class EventProviderAlias {}
final class EventProviderService extends EventProviderAlias {}

final class HttpEventProvider
    extends ServiceProvider
    implements DeferrableProvider {
    public function provides(): vec<class<nonnull>> {
        return vec[EventProviderService::class, EventProviderAlias::class];
    }

    <<__Override>>
    public function when(): vec<class<nonnull>> {
        return vec[RequestHandled::class];
    }

    <<__Override>>
    public function register(): void {
        $trace = $this->app->service<ProviderEventTrace>();
        $trace->steps[] = 'http register';
        \HH\Asio\join($trace->signals->dispatch(new ExplicitProviderSignal()));
        $this->app->withServices($services ==> {
            $services->singleton<EventProviderService>(
                $_ ==> new EventProviderService(),
            );
            $services->alias<EventProviderService, EventProviderAlias>();
        });
        $this->app
            ->service<HttpLifecycleEvents>()
            ->dispatcher
            ->listen(async $event ==> {
                if ($event is RequestHandled) $trace->steps[] = 'http listener';
            });
    }

    <<__Override>>
    public function boot(): void {
        $trace = $this->app->service<ProviderEventTrace>();
        $trace->steps[] = 'http boot';
        if ($trace->failBoot)
            throw new \RuntimeException('Deferred boot failed');
    }
}

final class ConsoleEventProvider
    extends ServiceProvider
    implements DeferrableProvider {
    public function provides(): vec<class<nonnull>> {
        return vec[];
    }

    <<__Override>>
    public function when(): vec<class<nonnull>> {
        return vec[CommandStarting::class];
    }

    <<__Override>>
    public function register(): void {
        $trace = $this->app->service<ProviderEventTrace>();
        $trace->steps[] = 'console register';
        $this->app
            ->service<Artisan>()
            ->events()
            ->listen(async $event ==> {
                if ($event is CommandStarting)
                    $trace->steps[] = 'console listener';
            });
    }

    <<__Override>>
    public function boot(): void {
        $this->app->service<ProviderEventTrace>()->steps[] = 'console boot';
    }
}

final class SignalEventProvider
    extends ServiceProvider
    implements DeferrableProvider {
    public function provides(): vec<class<nonnull>> {
        return vec[];
    }

    <<__Override>>
    public function when(): vec<class<nonnull>> {
        return vec[ProviderSignal::class, EagerProviderSignal::class];
    }

    <<__Override>>
    public function register(): void {
        $trace = $this->app->service<ProviderEventTrace>();
        $trace->steps[] = 'signal register';
        $trace->signals->listen(async $_event ==> {
            $trace->steps[] = 'signal listener';
        });
    }

    <<__Override>>
    public function boot(): void {
        $this->app->service<ProviderEventTrace>()->steps[] = 'signal boot';
    }
}

final class EagerListeningProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $trace = $this->app->service<ProviderEventTrace>();
        $trace->signals->listen(async $_event ==> {
            $trace->steps[] = 'eager listener';
        });
    }
}

final class EagerEmittingProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $trace = $this->app->service<ProviderEventTrace>();
        $trace->steps[] = 'eager register';
        \HH\Asio\join($trace->signals->dispatch(new EagerProviderSignal()));
    }
}

function event_provider_application(ProviderEventTrace $trace): Application {
    return Application::configure()
        ->withServices(
            $services ==> $services->instance<ProviderEventTrace>($trace),
        )
        ->withProviders(
            vec[HttpEventProvider::class, SignalEventProvider::class],
        )
        ->withRouting(($router, $_services) ==> {
            $router->get('/probe', async $_request ==> new Response(200, 'ok'));
        })
        ->create();
}

async function event_provider_http_retry(): Awaitable<void> {
    $trace = new ProviderEventTrace();
    $trace->failBoot = true;
    $app = event_provider_application($trace);
    $app->registered($registered ==> {
        invariant(
            $registered->isDeferredService(EventProviderAlias::class) &&
                !$registered->isBooted(),
            'Registered callbacks see advertised service keys before boot',
        );
        $trace->steps[] = 'registered';
    });
    $http = $app->service<HttpKernel>();
    try {
        await $http->handle(new Request('GET', '/probe'));
        invariant_violation('Expected the provider boot exception');
    } catch (\RuntimeException $failure) {
        invariant(
            $failure->getMessage() === 'Deferred boot failed' &&
                $app->getProvider(HttpEventProvider::class) is null &&
                $app->getProvider(SignalEventProvider::class) is null &&
                $app->isDeferredService(EventProviderAlias::class),
            'Failed event activation restores the provider and service triggers',
        );
    }

    $trace->failBoot = false;
    $response = await $http->handle(new Request('GET', '/probe'));
    invariant(
        $response->body === 'ok' &&
            !$app->isDeferredService(EventProviderAlias::class) &&
            \spl_object_hash($app->service<EventProviderAlias>()) ===
                \spl_object_hash($app->service<EventProviderService>()) &&
            $trace->steps ===
                vec[
                    'registered',
                    'http register',
                    'signal register',
                    'signal boot',
                    'http boot',
                    'http register',
                    'signal register',
                    'signal boot',
                    'http boot',
                ],
        'A fresh triggering event retries registration and retains its original listener snapshot',
    );
    $later = await $http->handle(new Request('GET', '/probe'));
    await $app->runWithEvents(
        () ==> $trace->signals->dispatch(new ExplicitProviderSignal()),
    );
    invariant(
        $later->body === 'ok' &&
            $trace->steps ===
                vec[
                    'registered',
                    'http register',
                    'signal register',
                    'signal boot',
                    'http boot',
                    'http register',
                    'signal register',
                    'signal boot',
                    'http boot',
                    'http listener',
                    'signal listener',
                ],
        'Later requests observe the registered listener exactly once',
    );

    $otherTrace = new ProviderEventTrace();
    $other = event_provider_application($otherTrace);
    $other->boot();
    $service = $other->service<EventProviderAlias>();
    $otherResponse = await $other->service<HttpKernel>()
        ->handle(new Request('GET', '/probe'));
    invariant(
        $service is EventProviderService &&
            $otherResponse->body === 'ok' &&
            $otherTrace->steps ===
                vec[
                    'http register',
                    'signal register',
                    'signal boot',
                    'http boot',
                    'http listener',
                ],
        'A separate application can resolve the alias before the event and boots its own provider',
    );
}

async function event_provider_custom_context(): Awaitable<void> {
    $firstTrace = new ProviderEventTrace();
    $first = Application::configure()
        ->withServices(
            $services ==> $services->instance<ProviderEventTrace>($firstTrace),
        )
        ->withProviders(
            vec[EagerEmittingProvider::class, SignalEventProvider::class],
        )
        ->create();
    $first->boot();
    invariant(
        $firstTrace->steps ===
            vec['eager register', 'signal register', 'signal boot'],
        'Triggers are installed before eager registration and a class and interface match activate once',
    );

    $secondTrace = new ProviderEventTrace();
    $second = Application::configure()
        ->withServices(
            $services ==> $services->instance<ProviderEventTrace>($secondTrace),
        )
        ->withProviders(vec[SignalEventProvider::class])
        ->create();
    $second->boot();
    await $secondTrace->signals->dispatch(new ExplicitProviderSignal());
    invariant(
        $secondTrace->steps === vec[],
        'A standalone dispatcher has no application provider context',
    );
    await $second->runWithEvents(
        () ==> $secondTrace->signals->dispatch(new ExplicitProviderSignal()),
    );
    await $first->runWithEvents(
        () ==> $firstTrace->signals->dispatch(new ExplicitProviderSignal()),
    );
    invariant(
        $secondTrace->steps === vec['signal register', 'signal boot'] &&
            $firstTrace->steps ===
                vec[
                    'eager register',
                    'signal register',
                    'signal boot',
                    'signal listener',
                ],
        'An interface trigger resolves only against the selected application',
    );
}

async function event_provider_listener_order(): Awaitable<void> {
    $trace = new ProviderEventTrace();
    $trace->signals->listenForResponse(async $_event ==> {
        $trace->steps[] = 'early listener';
        return $trace->veto ? EventDecision::veto() : 'early response';
    });
    $app = Application::configure()
        ->withServices(
            $services ==> $services->instance<ProviderEventTrace>($trace),
        )
        ->withProviders(
            vec[EagerListeningProvider::class, SignalEventProvider::class],
        )
        ->create();
    $app->boot();
    $trace->veto = true;
    $vetoed = await $app->runWithEvents(
        () ==> $trace->signals->dispatchResponses(new ExplicitProviderSignal()),
    );
    invariant(
        $vetoed === vec[] &&
            $trace->steps === vec['early listener'] &&
            $app->getProvider(SignalEventProvider::class) is null,
        'A listener registered before the manifest can veto the triggering event',
    );

    $trace->veto = false;
    $responses = await $app->runWithEvents(
        () ==> $trace->signals->dispatchResponses(new ExplicitProviderSignal()),
    );
    invariant(
        $responses === vec['early response', null] &&
            $trace->steps ===
                vec[
                    'early listener',
                    'early listener',
                    'signal register',
                    'signal boot',
                    'eager listener',
                ],
        'Deferred registration runs between pre-bootstrap and eager listeners and preserves their responses',
    );
}

async function event_provider_console(): Awaitable<void> {
    $trace = new ProviderEventTrace();
    $app = Application::configure()
        ->withServices(
            $services ==> $services->instance<ProviderEventTrace>($trace),
        )
        ->withProviders(vec[ConsoleEventProvider::class])
        ->withCommands(($artisan, $_services) ==> {
            $artisan->command('probe:event-provider', 0, 0, async $_args ==> {
                $trace->steps[] = 'console command';
            });
        })
        ->create();
    $kernel = $app->service<ConsoleKernel>();

    $firstStatus = await $kernel->handle(vec['probe:event-provider']);
    $secondStatus = await $kernel->handle(vec['probe:event-provider']);
    invariant(
        $firstStatus === 0 &&
            $secondStatus === 0 &&
            $trace->steps ===
                vec[
                    'console register',
                    'console boot',
                    'console command',
                    'console listener',
                    'console command',
                ],
        'Artisan command-start events activate and boot an event-only provider before the command',
    );
}

<<__EntryPoint>>
async function deferred_provider_events_test(): Awaitable<void> {
    await event_provider_http_retry();
    await event_provider_custom_context();
    await event_provider_listener_order();
    await event_provider_console();
    echo "Deferred provider event activation passed\n";
}
