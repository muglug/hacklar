namespace Illuminate\Events;

use type Illuminate\Support\ServiceProvider;

/**
 * Laravel's Illuminate\Events\EventServiceProvider. Laravel's "events"
 * binding is one dispatcher for every event. Dispatchers here are typed by
 * their event and the container keys services by class, so the binding is
 * the application's untyped Dispatcher<mixed>; typed dispatchers are made
 * where their events are declared. Laravel's queue resolver is not set:
 * queued listeners are given their JobQueue (Dispatcher::listenQueued,
 * QueuedClosure::resolve).
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class EventServiceProvider extends ServiceProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Dispatcher<mixed>>(
                $container ==> new Dispatcher<mixed>($container),
            );
        });
    }
}
