namespace Illuminate\Foundation\Support\Providers;

use namespace HH\Lib\{C, Dict};
use type Illuminate\Events\{Dispatcher, EventCallback};
use type Illuminate\Support\Facades\Event;

/**
 * Laravel's application EventServiceProvider: registers the listeners and
 * subscribers the subclass maps, on the Event facade's dispatcher, while
 * the application boots. Hack differences:
 * - Listeners are callbacks rather than class names (Hack cannot build a
 *   listener from its name), keyed by the event's class name (nameof);
 *   each listens on the untyped Dispatcher<mixed> and is called only for
 *   events of its mapped class.
 * - Subscribers are subscriber callbacks, as Dispatcher::subscribe() takes.
 * - Events are never discovered: discovery scans class files and reflects
 *   on handle() parameters (DiscoverEvents is not ported), so
 *   shouldDiscoverEvents() is false and the discovery path methods are not
 *   ported.
 * - Model observers are registered on each typed model, so $observers is
 *   not ported.
 * - The Registered event's verification listener is the application's to
 *   register, as SendEmailVerificationNotification::handle() is typed on
 *   the user class.
 */
/* HAKANA_IGNORE[UnusedClass] Applications extend it. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Applications extend it with their listeners. */
class EventServiceProvider extends \Illuminate\Support\ServiceProvider {
    // The event handler mappings for the application.
    protected dict<string, vec<EventCallback<mixed>>> $listen = dict[];

    // The subscribers to register.
    protected vec<(function(Dispatcher<mixed>): vec<EventCallback<mixed>>)>
        $subscribe = vec[];

    // Register the application's event listeners.
    <<__Override>>
    public function register(): void {
        $this->booting(() ==> {
            foreach ($this->getEvents() as $event => $listeners) {
                foreach ($listeners as $listener)
                    Event::listen(self::forEvent($event, $listener));
            }
            foreach ($this->subscribe as $subscriber)
                Event::subscribe($subscriber);
        });
    }

    // Get the events and handlers.
    public function listens(): dict<string, vec<EventCallback<mixed>>> {
        return $this->listen;
    }

    // Get the discovered events and listeners for the application: the
    // mapped listeners, as events are not discovered.
    public function getEvents(): dict<string, vec<EventCallback<mixed>>> {
        return Dict\filter(
            $this->listens(),
            $listeners ==> !C\is_empty($listeners),
        );
    }

    // Determine if events and listeners should be automatically discovered.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function shouldDiscoverEvents(): bool {
        return false;
    }

    // A listener called only for events of the mapped class.
    private static function forEvent(
        string $event,
        EventCallback<mixed> $listener,
    ): EventCallback<mixed> {
        return async (mixed $dispatched) ==> {
            if (!\is_a($dispatched, $event)) return null;
            return await $listener($dispatched);
        };
    }
}
