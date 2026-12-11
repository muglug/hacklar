namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Support\Facades\EventBinding;
use type Illuminate\Container\Container;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Support\Facades\{Event, Facade};
use type Illuminate\Support\Testing\Fakes\EventFake;

/**
 * Port of laravel/framework tests/Support/SupportFacadesEventTest.php.
 *
 * The test double dispatcher is a real Dispatcher<mixed> with a listener
 * that counts the events it receives, bound through EventBinding as
 * EventServiceProvider binds it. fakeFor() takes an async callback.
 * Left out: the cache cases (testFakeSwapsDispatchersInResolvedCacheRepositories,
 * testCacheFlushDispatchesEvent, testCacheFlushLocksDispatchesEvent) and
 * the Model and cache repository checks in testFakeForSwapsDispatchers:
 * cache repositories and models have their own typed dispatchers here
 * rather than the application's, so faking the Event facade does not
 * swap them.
 */
final class SupportFacadesEventTest extends TestCase {
    private Dispatcher<mixed> $events;
    private \HH\Lib\Ref<int> $dispatched;

    public function __construct() {
        $this->events = new Dispatcher<mixed>();
        $this->dispatched = new \HH\Lib\Ref(0);
    }

    <<__Override>>
    protected function setUp(): void {
        $container = new Container();
        $this->events = new Dispatcher<mixed>($container);
        $this->dispatched = new \HH\Lib\Ref(0);
        $dispatched = $this->dispatched;
        $this->events->listen(async $_ ==> {
            $dispatched->value++;
        });
        $container->instance<EventBinding>(new EventBinding($this->events));
        Facade::setFacadeApplication($container);
    }

    <<__Override>>
    protected function tearDown(): void {
        Facade::clearResolvedInstances();
        Facade::setFacadeApplication(null);
    }

    // A Hack addition: makeListener() is public, as in Laravel, so the
    // facade forwards it.
    public async function testMakeListenerThroughTheFacade(): Awaitable<void> {
        $seen = new \HH\Lib\Ref<mixed>(null);
        $listener = Event::makeListener(async $event ==> {
            $seen->value = $event;
        });
        await $listener('payload', null);
        self::assertSame('payload', $seen->value);
    }

    public async function testFakeFor(): Awaitable<void> {
        await Event::fakeFor(async () ==> {
            await (new FakeForStub())->dispatch();

            Event::assertDispatched<EventStub>();
        });
        self::assertSame(0, $this->dispatched->value);

        await (new FakeForStub())->dispatch();
        self::assertSame(1, $this->dispatched->value);
    }

    public async function testFakeForSwapsDispatchers(): Awaitable<void> {
        await Event::fakeFor(async () ==> {
            self::assertInstanceOf(EventFake::class, Event::getFacadeRoot());
        });

        self::assertSame($this->events, Event::getFacadeRoot());
    }

    public async function testFakeExceptForLetsAllowedEventsThrough(
    ): Awaitable<void> {
        await Event::fakeExceptFor(
            async () ==> {
                await (new FakeForStub())->dispatch();
                Event::assertNotDispatched<EventStub>();
            },
            vec[EventStub::class],
        );
        self::assertSame(1, $this->dispatched->value);
    }
}

final class FakeForStub {
    public async function dispatch(): Awaitable<void> {
        await Event::dispatch(new EventStub());
    }
}

final class EventStub {}

<<__EntryPoint>>
async function laravel_support_facades_event_test(): Awaitable<void> {
    await (new SupportFacadesEventTest())->run();
}
