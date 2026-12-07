namespace Hacklar\Test\Laravel\Events;

use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Events\{Dispatcher, EventCallback};

/**
 * Port of laravel/framework tests/Events/EventsSubscriberTest.php.
 *
 * A Hack subscriber is its subscribe method as a function: it receives
 * the dispatcher and returns the listeners to register. Laravel's
 * mapping of event names to Class@method listeners becomes a
 * Dispatcher<SubscriberEvent> whose returned listeners each handle one of
 * the event classes; the static $string is an instance Ref. Laravel's
 * test double, which checks subscribe() receives the dispatcher, is a
 * recording closure.
 *
 * Nothing is left out.
 */
final class EventsSubscriberTest extends TestCase {
    public function testEventSubscribeCanAcceptObject(): void {
        $d = new Dispatcher<SubscriberEvent>();
        $received = new Ref<?Dispatcher<SubscriberEvent>>(null);

        $d->subscribe($e ==> {
            $received->value = $e;
            return vec[];
        });

        self::assertSame($d, $received->value);
    }

    public async function testEventSubscribeCanReturnMappings(
    ): Awaitable<void> {
        $d = new Dispatcher<SubscriberEvent>();
        $subscriber = new DeclarativeSubscriber();
        $d->subscribe($events ==> $subscriber->subscribe($events));

        await $d->dispatch(new MyEvent1());
        self::assertSame('L1_L2_', $subscriber->string->value);

        await $d->dispatch(new MyEvent2());
        self::assertSame('L1_L2_L3', $subscriber->string->value);
    }
}

interface SubscriberEvent {}

final class MyEvent1 implements SubscriberEvent {}

final class MyEvent2 implements SubscriberEvent {}

final class DeclarativeSubscriber {
    public Ref<string> $string;

    public function __construct() {
        $this->string = new Ref('');
    }

    public function subscribe(
        Dispatcher<SubscriberEvent> $_events,
    ): vec<EventCallback<SubscriberEvent>> {
        return vec[
            async $event ==> {
                if ($event is MyEvent1) $this->listener1();
            },
            async $event ==> {
                if ($event is MyEvent1) $this->listener2();
            },
            async $event ==> {
                if ($event is MyEvent2) $this->listener3();
            },
        ];
    }

    public function listener1(): void {
        $this->string->value .= 'L1_';
    }

    public function listener2(): void {
        $this->string->value .= 'L2_';
    }

    public function listener3(): void {
        $this->string->value .= 'L3';
    }
}

<<__EntryPoint>>
async function laravel_events_events_subscriber_test(): Awaitable<void> {
    await (new EventsSubscriberTest())->run();
}
