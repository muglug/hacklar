namespace Hacklar\Test\Laravel\Support;

use namespace HH\Lib\Vec;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Events\Dispatcher as EventDispatcher;
use type Illuminate\Support\Testing\Fakes\EventFake;

/**
 * Port of laravel/framework tests/Support/SupportTestingEventFakeTest.php.
 *
 * Hack-forced differences: the fake and its dispatcher are typed to an
 * event type, and events are picked by the type argument where Laravel
 * takes a class name or a closure typed by its parameter (closure
 * reflection), so testAssertDispatchedWithClosure passes the class as the
 * type argument with the closure. assertListening() takes the listener
 * callback given to listen(), or a queued listener's name, where Laravel
 * reads the listener class out of the wrapping closure by reflection.
 * except() takes truth tests on the event where Laravel also takes event
 * names, and there are no wildcard listeners or string events with
 * payloads, so testAssertDispatchedWithIgnore picks event objects with the
 * constructor's truth test; testExcept is Hack-only. Failed
 * assertions throw invariant violations with the fake's own messages.
 * Left out: testAssertDispatchedWithCallbackInt (the fake takes a count
 * through assertDispatchedTimes()) and
 * testAssertDispatchedWithArrayOfProperties (property matching by
 * reflection).
 */
final class SupportTestingEventFakeTest extends TestCase {
    private EventFake<EventFakeStub> $fake;

    public function __construct() {
        $this->fake = new EventFake(null, new EventDispatcher());
    }

    <<__Override>>
    protected function setUp(): void {
        $this->fake = new EventFake(null, new EventDispatcher());
    }

    public async function testAssertDispatched(): Awaitable<void> {
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatched<EventFakeEventStub>(),
            'The expected event was not dispatched',
        );

        await $this->fake->dispatch(new EventFakeEventStub());

        $this->fake->assertDispatched<EventFakeEventStub>();
    }

    public async function testAssertDispatchedWithClosure(): Awaitable<void> {
        await $this->fake->dispatch(new EventFakeEventStub());

        $this->fake->assertDispatched<EventFakeEventStub>($_event ==> true);
    }

    public function testAssertListening(): void {
        $dispatcher = new EventDispatcher<EventFakeStub>();
        $listener = async (EventFakeStub $_event) ==> null;
        $dispatcher->listen($listener);

        $fake = new EventFake(null, $dispatcher);

        $fake->assertListening($listener);
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $fake->assertListening(async $_event ==> null),
            'The event does not have the [Closure] listener attached to it',
        );
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $fake->assertListening('ListenerStub'),
            'The event does not have the [ListenerStub] listener attached to it',
        );
    }

    public async function testAssertDispatchedOnce(): Awaitable<void> {
        await $this->fake->dispatch(new EventFakeEventStub());
        await $this->fake->dispatch(new EventFakeEventStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatchedOnce<EventFakeEventStub>(),
            'The expected event was dispatched 2 times instead of 1 times',
        );

        $this->fake->assertDispatchedTimes<EventFakeEventStub>(2);
    }

    public async function testAssertDispatchedTimes(): Awaitable<void> {
        await $this->fake->dispatch(new EventFakeEventStub());
        await $this->fake->dispatch(new EventFakeEventStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertDispatchedTimes<EventFakeEventStub>(1),
        );

        $this->fake->assertDispatchedTimes<EventFakeEventStub>(2);
    }

    public async function testAssertNotDispatched(): Awaitable<void> {
        $this->fake->assertNotDispatched<EventFakeEventStub>();

        await $this->fake->dispatch(new EventFakeEventStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNotDispatched<EventFakeEventStub>(),
            'The unexpected event was dispatched',
        );
    }

    public async function testAssertNotDispatchedWithClosure(
    ): Awaitable<void> {
        await $this->fake->dispatch(new EventFakeEventStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake
                ->assertNotDispatched<EventFakeEventStub>($_event ==> true),
            'The unexpected event was dispatched',
        );
    }

    public async function testAssertDispatchedWithIgnore(): Awaitable<void> {
        $dispatcher = new EventDispatcher<EventFakeStub>();
        $passedThrough = new Ref(vec[]);
        $dispatcher->listen(async $event ==> {
            $passedThrough->value[] = $event->name;
            return null;
        });

        $fake = new EventFake(
            $event ==> $event->name === 'Foo' ||
                ($event->name === 'Bar' && $event->id === 1),
            $dispatcher,
        );

        await $fake->dispatch(new EventFakeStub('Foo'));
        await $fake->dispatch(new EventFakeStub('Bar', 1));
        await $fake->dispatch(new EventFakeStub('Baz'));

        self::assertSame(
            vec['Foo', 'Bar'],
            Vec\map($fake->recorded(), $event ==> $event->name),
        );
        self::assertSame(vec['Baz'], $passedThrough->value);
    }

    // Laravel's except(): the events it names reach the dispatcher.
    public async function testExcept(): Awaitable<void> {
        $dispatcher = new EventDispatcher<EventFakeStub>();
        $passedThrough = new Ref(vec[]);
        $dispatcher->listen(async $event ==> {
            $passedThrough->value[] = $event->name;
            return null;
        });

        $fake = (new EventFake(null, $dispatcher))->except(
            $event ==> $event->name === 'Foo',
            $event ==> $event->name === 'Bar' && $event->id === 1,
        );

        await $fake->dispatch(new EventFakeStub('Foo'));
        await $fake->dispatch(new EventFakeStub('Bar', 1));
        await $fake->dispatch(new EventFakeStub('Bar', 2));

        self::assertSame(
            vec['Bar'],
            Vec\map($fake->recorded(), $event ==> $event->name),
        );
        self::assertSame(vec['Foo', 'Bar'], $passedThrough->value);
    }

    public async function testAssertNothingDispatched(): Awaitable<void> {
        $this->fake->assertNothingDispatched();

        await $this->fake->dispatch(new EventFakeEventStub());
        await $this->fake->dispatch(new EventFakeEventStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNothingDispatched(),
            "2 unexpected events were dispatched:\n\n- ".
            nameof EventFakeEventStub.
            " dispatched 2 times\n",
        );
    }
}

<<__Sealed(EventFakeEventStub::class)>>
class EventFakeStub {
    public function __construct(public string $name = '', public int $id = 0) {}
}

final class EventFakeEventStub extends EventFakeStub {}

<<__EntryPoint>>
async function laravel_support_testing_event_fake_test(): Awaitable<void> {
    await (new SupportTestingEventFakeTest())->run();
}
