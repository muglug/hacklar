namespace Hacklar\Test\Laravel\Integration\Events;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Support\Testing\Fakes\EventFake;

final class EventFakeTestNonImportantEvent {}

// The string event 'test'.
final class EventFakeTestEvent {}

// The string event 'non-fake-event'.
final class EventFakeTestNonFakeEvent {}

// The string event 'important-event'.
final class EventFakeTestImportantEvent {}

final class EventFakeTestShouldDispatchAfterCommitEvent
    implements \Illuminate\Contracts\Events\ShouldDispatchAfterCommit {}

/**
 * Port of laravel/framework tests/Integration/Events/EventFakeTest.php.
 *
 * Event::fake($events) is an EventFake over the application's dispatcher
 * whose truth test picks the faked event classes; fakeExcept() fakes every
 * class but the given ones. The dispatcher is typed to its events, so the
 * string events 'test', 'non-fake-event' and 'important-event' are event
 * classes and each listener is registered for every event (only one event
 * class is dispatched per case). DB::transaction() is a transaction on an
 * in-memory SQLite connection, passed to dispatch() as the Hack dispatcher
 * takes it. A failed assertion throws an invariant violation with
 * Laravel's message.
 *
 * Left out:
 * - testNonFakedEventGetsProperlyDispatched and testAssertListening: they
 *   observe Eloquent model events through the event dispatcher and listen
 *   with class, "Class@method" and [class, method] listeners; Hack model
 *   events and listeners are typed callbacks.
 * - testMissingMethodsAreForwarded: macros and __call are not ported.
 */
final class EventFakeTest extends TestCase {
    private static function fake(
        vec<classname<nonnull>> $eventsToFake = vec[],
    ): EventFake<mixed> {
        return new EventFake<mixed>(
            $event ==> \HH\Lib\C\is_empty($eventsToFake) ||
                self::isAny($event, $eventsToFake),
            new Dispatcher<mixed>(),
        );
    }

    private static function fakeExcept(
        vec<classname<nonnull>> $eventsToAllow,
    ): EventFake<mixed> {
        return new EventFake<mixed>(
            $event ==> !self::isAny($event, $eventsToAllow),
            new Dispatcher<mixed>(),
        );
    }

    private static function isAny(
        mixed $event,
        vec<classname<nonnull>> $classes,
    ): bool {
        // Not is_a(): Hakana reports its class argument as unused.
        return \is_object($event) &&
            \HH\Lib\C\any(
                $classes,
                $class ==> \get_class($event) === $class ||
                    \is_subclass_of($event, $class),
            );
    }

    public async function testNonFakedEventGetsProperlyDispatchedAndReturnsResponses(
    ): Awaitable<void> {
        $events = self::fake(vec[EventFakeTestNonImportantEvent::class]);
        $events->listen(async $_ ==> null);
        $events->listen(async $_ ==> 'two');
        $events->listen(async $_ ==> null);

        self::assertEquals(
            vec[null, 'two', null],
            await $events->dispatch(new EventFakeTestEvent()),
        );

        $events->assertNotDispatched<EventFakeTestNonImportantEvent>();
    }

    public async function testNonFakedEventGetsProperlyDispatchedAndCancelsFutureListeners(
    ): Awaitable<void> {
        $events = self::fake(vec[EventFakeTestNonImportantEvent::class]);
        $events->listen(async $_ ==> null);
        $events->listen(async $_ ==> false);
        $events->listen(async $_ ==> {
            self::fail('should not be called');
        });

        self::assertEquals(
            vec[null],
            await $events->dispatch(new EventFakeTestEvent()),
        );

        $events->assertNotDispatched<EventFakeTestNonImportantEvent>();
    }

    public async function testNonFakedHaltedEventGetsProperlyDispatchedAndReturnsResponse(
    ): Awaitable<void> {
        $events = self::fake(vec[EventFakeTestNonImportantEvent::class]);
        $events->listen(async $_ ==> null);
        $events->listen(async $_ ==> 'two');
        $events->listen(async $_ ==> {
            self::fail('should not be called');
        });

        self::assertSame('two', await $events->until(new EventFakeTestEvent()));

        $events->assertNotDispatched<EventFakeTestNonImportantEvent>();
    }

    public async function testFakeExceptAllowsGivenEventToBeDispatched(
    ): Awaitable<void> {
        $events = self::fakeExcept(vec[EventFakeTestNonImportantEvent::class]);

        await $events->dispatch(new EventFakeTestNonImportantEvent());

        $events->assertNotDispatched<EventFakeTestNonImportantEvent>();
    }

    public async function testFakeExceptAllowsGivenEventsToBeDispatched(
    ): Awaitable<void> {
        $events = self::fakeExcept(vec[
            EventFakeTestNonImportantEvent::class,
            EventFakeTestNonFakeEvent::class,
        ]);

        await $events->dispatch(new EventFakeTestNonImportantEvent());
        await $events->dispatch(new EventFakeTestNonFakeEvent());

        $events->assertNotDispatched<EventFakeTestNonImportantEvent>();
        $events->assertNotDispatched<EventFakeTestNonFakeEvent>();
    }

    public async function testEventsListedInExceptAreProperlyDispatched(
    ): Awaitable<void> {
        $events = self::fake()
            ->except($event ==> $event is EventFakeTestImportantEvent);

        $events->listen(async $event ==> {
            return $event is EventFakeTestEvent ? 'test' : 'important';
        });

        self::assertEquals(
            null,
            await $events->dispatch(new EventFakeTestEvent()),
        );
        self::assertEquals(
            vec['important'],
            await $events->dispatch(new EventFakeTestImportantEvent()),
        );
    }

    public async function testShouldDispatchAfterCommitEventsAreNotDispatchedIfTransactionFails(
    ): Awaitable<void> {
        $events = self::fake();
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );

        try {
            await $db->transaction(async $tx ==> {
                await $events->dispatch(
                    new EventFakeTestShouldDispatchAfterCommitEvent(),
                    $tx,
                );

                throw new \Exception('foo');
            });
        } catch (\Exception $_) {
        }

        $events
            ->assertNotDispatched<
                EventFakeTestShouldDispatchAfterCommitEvent,
            >();
        await $db->close();
    }

    public async function testShouldDispatchAfterCommitEventsAreDispatchedIfTransactionSucceeds(
    ): Awaitable<void> {
        $events = self::fake();
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );

        await $db->transaction(async $tx ==> {
            await $events->dispatch(
                new EventFakeTestShouldDispatchAfterCommitEvent(),
                $tx,
            );
        });

        $events->assertDispatched<
            EventFakeTestShouldDispatchAfterCommitEvent,
        >();
        await $db->close();
    }

    public async function testShouldDispatchAfterCommitEventsAreDispatchedIfThereIsNoTransaction(
    ): Awaitable<void> {
        $events = self::fake();

        await $events->dispatch(
            new EventFakeTestShouldDispatchAfterCommitEvent(),
        );
        $events->assertDispatched<
            EventFakeTestShouldDispatchAfterCommitEvent,
        >();
    }

    public async function testAssertNothingDispatchedShouldDispatchAfterCommit(
    ): Awaitable<void> {
        $events = self::fake();
        $events->assertNothingDispatched();

        await $events->dispatch(
            new EventFakeTestShouldDispatchAfterCommitEvent(),
        );
        await $events->dispatch(
            new EventFakeTestShouldDispatchAfterCommitEvent(),
        );

        try {
            $events->assertNothingDispatched();
            self::fail();
        } catch (\HH\InvariantException $e) {
            self::assertStringContainsString(
                "2 unexpected events were dispatched:\n\n- ".
                nameof EventFakeTestShouldDispatchAfterCommitEvent.
                ' dispatched 2 times',
                $e->getMessage(),
            );
        }
    }
}

<<__EntryPoint>>
async function laravel_integration_events_event_fake_test(): Awaitable<void> {
    await (new EventFakeTest())->run();
}
