namespace Hacklar\Test\Laravel\Events;

use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Events\Dispatcher;
use type Hacklar\Test\Laravel\Events\Fixtures\ExampleEvent;

/**
 * Port of laravel/framework tests/Events/EventsDispatcherTest.php.
 *
 * A Hack dispatcher is typed to its event, so the string-named events
 * become event classes defined here: an event carrying a value stands in
 * for a name and payload, and events that Laravel dispatches by name on
 * one dispatcher ('foo' and 'bar') are subclasses of a shared base class
 * on a Dispatcher of that base. dispatch($event, $payload, true) is
 * until(). Laravel's $_SERVER state is a Ref.
 *
 * Left out:
 * - testContainerResolutionOfEventHandlersWithDefaultMethods,
 *   testListenersObjectsCreationOrder, testInvokeIsCalled and the class
 *   half of test_Listener_object_creation_is_lazy: listeners are
 *   callables; class-string and Class@method listeners resolved through
 *   the container are not ported (no runtime magic). The halting half of
 *   the lazy-creation test is kept with closures.
 * - testWildcardListeners, testWildcardListenersWithResponses,
 *   testWildcardListenersCacheFlushing, testWildcardListenersCanBeRemoved,
 *   testWildcardCacheIsClearedWhenListenersAreRemoved,
 *   testHasWildcardListeners, testWildcardListenersCanBeFound and
 *   testEventPassedFirstToWildcards: wildcards match string event names.
 *   A listener on a dispatcher typed to a shared base class or interface
 *   hears every event of that type, which testInterfacesWork covers.
 * - testClassesWorkWithAnonymousListeners: Laravel reads the closure's
 *   parameter type to pick the event; here the dispatcher's type argument
 *   names it, as in testClassesWork.
 * - testEventDispatchesUsingNamedArguments: the Dispatchable trait's
 *   static dispatch() resolves the dispatcher from the container.
 */
final class EventsDispatcherTest extends TestCase {
    public async function testBasicEventExecution(): Awaitable<void> {
        $test = new Ref('');
        $d = new Dispatcher<ValueEvent>();
        $d->listen(async $event ==> {
            $test->value = $event->value;
        });
        $response = await $d->dispatch(new ValueEvent('bar'));

        self::assertEquals(vec[null], $response);
        self::assertSame('bar', $test->value);

        // we can still add listeners after the event has fired
        $d->listen(async $event ==> {
            $test->value .= $event->value;
        });

        await $d->dispatch(new ValueEvent('bar'));
        self::assertSame('barbar', $test->value);
    }

    public async function testDeferEventExecution(): Awaitable<void> {
        $test = new Ref<?string>(null);
        $d = new Dispatcher<ValueEvent>();
        $d->listen(async $event ==> {
            $test->value = $event->value;
        });

        $result = await $d->defer(async () ==> {
            await $d->dispatch(new ValueEvent('bar'));
            self::assertNull($test->value);

            return 'callback_result';
        });

        self::assertSame('callback_result', $result);
        self::assertSame('bar', $test->value);
    }

    public async function testDeferMultipleEvents(): Awaitable<void> {
        $test = new Ref(vec[]);
        $d = new Dispatcher<NamedEvent>();
        $d->listen(async $event ==> {
            $test->value[] = $event->value;
        });
        await $d->defer(async () ==> {
            await $d->dispatch(new FooEvent('foo'));
            await $d->dispatch(new BarEvent('bar'));
            self::assertSame(vec[], $test->value);
        });

        self::assertSame(vec['foo', 'bar'], $test->value);
    }

    public async function testDeferNestedEvents(): Awaitable<void> {
        $test = new Ref(vec[]);
        $d = new Dispatcher<ValueEvent>();
        $d->listen(async $event ==> {
            $test->value[] = $event->value;
        });

        await $d->defer(async () ==> {
            await $d->dispatch(new ValueEvent('outer1'));

            await $d->defer(async () ==> {
                await $d->dispatch(new ValueEvent('inner'));
                self::assertSame(vec[], $test->value);
            });

            self::assertSame(vec['inner'], $test->value);
            await $d->dispatch(new ValueEvent('outer2'));
        });

        self::assertSame(vec['inner', 'outer1', 'outer2'], $test->value);
    }

    public async function testDeferSpecificEvents(): Awaitable<void> {
        $test = new Ref(vec[]);
        $d = new Dispatcher<NamedEvent>();
        $d->listen(async $event ==> {
            $test->value[] = $event->value;
        });

        await $d->defer(
            async () ==> {
                await $d->dispatch(new FooEvent('deferred'));
                await $d->dispatch(new BarEvent('immediate'));

                self::assertSame(vec['immediate'], $test->value);
            },
            keyset[nameof FooEvent],
        );

        self::assertSame(vec['immediate', 'deferred'], $test->value);
    }

    public async function testDeferSpecificNestedEvents(): Awaitable<void> {
        $test = new Ref(vec[]);
        $d = new Dispatcher<NamedEvent>();
        $d->listen(async $event ==> {
            $test->value[] = $event->value;
        });

        await $d->defer(
            async () ==> {
                await $d->dispatch(new FooEvent('outer-deferred'));
                await $d->dispatch(new BarEvent('outer-immediate'));

                self::assertSame(vec['outer-immediate'], $test->value);

                await $d->defer(
                    async () ==> {
                        await $d->dispatch(new FooEvent('inner-deferred'));
                        await $d->dispatch(new BarEvent('inner-immediate'));

                        self::assertSame(
                            vec['outer-immediate', 'inner-immediate'],
                            $test->value,
                        );
                    },
                    keyset[nameof FooEvent],
                );

                self::assertSame(
                    vec['outer-immediate', 'inner-immediate', 'inner-deferred'],
                    $test->value,
                );
            },
            keyset[nameof FooEvent],
        );

        self::assertSame(
            vec[
                'outer-immediate',
                'inner-immediate',
                'inner-deferred',
                'outer-deferred',
            ],
            $test->value,
        );
    }

    public async function testDeferSpecificObjectEvents(): Awaitable<void> {
        $test = new Ref(vec[]);
        $d = new Dispatcher<DeferEvent>();

        $d->listen(async $event ==> {
            if ($event is DeferTestEvent) $test->value[] = 'DeferTestEvent';
        });

        $d->listen(async $event ==> {
            if ($event is ImmediateTestEvent)
                $test->value[] = 'ImmediateTestEvent';
        });

        await $d->defer(
            async () ==> {
                await $d->dispatch(new DeferTestEvent());
                await $d->dispatch(new ImmediateTestEvent());

                self::assertSame(vec['ImmediateTestEvent'], $test->value);
            },
            keyset[nameof DeferTestEvent],
        );

        self::assertSame(
            vec['ImmediateTestEvent', 'DeferTestEvent'],
            $test->value,
        );
    }

    public async function testHaltingEventExecution(): Awaitable<void> {
        $d = new Dispatcher<ValueEvent>();
        $d->listen(async $_event ==> {
            self::assertTrue(true);

            return 'here';
        });
        $d->listen(async $_event ==> {
            throw new \Exception('should not be called');
        });

        $response = await $d->until(new ValueEvent('bar'));
        self::assertSame('here', $response);

        $response = await $d->until(new ValueEvent('bar'));
        self::assertSame('here', $response);
    }

    public async function testResponseWhenNoListenersAreSet(): Awaitable<void> {
        $d = new Dispatcher<ValueEvent>();
        $response = await $d->dispatch(new ValueEvent());

        self::assertSame(vec[], $response);

        $response = await $d->until(new ValueEvent());
        self::assertNull($response);
    }

    public async function testReturningFalseStopsPropagation(
    ): Awaitable<void> {
        $test = new Ref<?string>(null);
        $d = new Dispatcher<ValueEvent>();
        $d->listen(async $event ==> {
            return $event->value;
        });

        $d->listen(async $event ==> {
            $test->value = $event->value;

            return false;
        });

        $d->listen(async $_event ==> {
            throw new \Exception('should not be called');
        });

        $response = await $d->dispatch(new ValueEvent('bar'));

        self::assertSame('bar', $test->value);
        self::assertEquals(vec['bar'], $response);
    }

    public async function testReturningFalsyValuesContinuesPropagation(
    ): Awaitable<void> {
        $d = new Dispatcher<ValueEvent>();
        $d->listen(async $_ ==> {
            return 0;
        });
        $d->listen(async $_ ==> {
            return vec[];
        });
        $d->listen(async $_ ==> {
            return '';
        });
        $d->listen(async $_ ==> {
        });

        $response = await $d->dispatch(new ValueEvent('bar'));

        self::assertEquals(vec[0, vec[], '', null], $response);
    }

    public async function testQueuedEventsAreFired(): Awaitable<void> {
        $test = new Ref<?string>(null);
        $d = new Dispatcher<ValueEvent>();
        $d->listen(async $event ==> {
            $test->value = $event->value;
        });
        $d->push(new ValueEvent('taylor'));
        $d->listen(async $event ==> {
            $test->value = ($test->value ?? '').'_'.$event->value;
        });

        self::assertNull($test->value);
        await $d->flush();
        $d->listen(async $event ==> {
            $test->value = ($test->value ?? '').$event->value;
        });
        self::assertSame('taylor_taylor', $test->value);
    }

    public async function testQueuedEventsCanBeForgotten(): Awaitable<void> {
        $test = new Ref('unset');
        $d = new Dispatcher<ValueEvent>();
        $d->push(new ValueEvent('taylor'));
        $d->listen(async $event ==> {
            $test->value = $event->value;
        });

        $d->forgetPushed();
        await $d->flush();
        self::assertSame('unset', $test->value);
    }

    public async function testMultiplePushedEventsWillGetFlushed(
    ): Awaitable<void> {
        $test = new Ref('');
        $d = new Dispatcher<ValueEvent>();
        $d->push(new ValueEvent('taylor '));
        $d->push(new ValueEvent('otwell'));
        $d->listen(async $event ==> {
            $test->value .= $event->value;
        });

        await $d->flush();
        self::assertSame('taylor otwell', $test->value);
    }

    public async function testPushMethodCanAcceptObjectAsPayload(
    ): Awaitable<void> {
        $test = new Ref<?ExampleEvent>(null);
        $d = new Dispatcher<ExampleEvent>();
        $e = new ExampleEvent();
        $d->push($e);
        $d->listen(async $payload ==> {
            $test->value = $payload;
        });

        await $d->flush();

        self::assertSame($e, $test->value);
    }

    public async function testListenersCanBeRemoved(): Awaitable<void> {
        $test = new Ref<?string>(null);
        $d = new Dispatcher<ValueEvent>();
        $d->listen(async $_ ==> {
            $test->value = 'foo';
        });
        $d->forget();
        await $d->dispatch(new ValueEvent());

        self::assertNull($test->value);
    }

    public function testListenersCanBeFound(): void {
        $d = new Dispatcher<ValueEvent>();
        self::assertFalse($d->hasListeners());

        $d->listen(async $_ ==> {
            //
        });
        self::assertTrue($d->hasListeners());
    }

    public async function testClassesWork(): Awaitable<void> {
        $test = new Ref<?string>(null);
        $d = new Dispatcher<ExampleEvent>();
        $d->listen(async $_ ==> {
            $test->value = 'baz';
        });
        await $d->dispatch(new ExampleEvent());

        self::assertSame('baz', $test->value);
    }

    public async function testEventClassesArePayload(): Awaitable<void> {
        $test = new Ref<?ExampleEvent>(null);
        $d = new Dispatcher<ExampleEvent>();
        $d->listen(async $payload ==> {
            $test->value = $payload;
        });
        $e = new ExampleEvent();
        await $d->dispatch($e);

        self::assertSame($e, $test->value);
    }

    public async function testInterfacesWork(): Awaitable<void> {
        $test = new Ref<?string>(null);
        $d = new Dispatcher<SomeEventInterface>();
        $d->listen(async $_ ==> {
            $test->value = 'bar';
        });
        await $d->dispatch(new AnotherEvent());

        self::assertSame('bar', $test->value);
    }

    public async function testBothClassesAndInterfacesWork(): Awaitable<void> {
        $test = new Ref<vec<SomeEventInterface>>(vec[]);
        $test1 = new Ref<?string>(null);
        $test2 = new Ref<?string>(null);
        $d = new Dispatcher<SomeEventInterface>();
        // The class listener narrows the interface's events to the class.
        $d->listen(async $p ==> {
            if (!($p is AnotherEvent)) return;
            $test->value[] = $p;
            $test1->value = 'fooo';
        });
        $d->listen(async $p ==> {
            $test->value[] = $p;
            $test2->value = 'baar';
        });
        $e = new AnotherEvent();
        await $d->dispatch($e);

        self::assertSame($e, $test->value[0]);
        self::assertSame($e, $test->value[1]);
        self::assertSame('fooo', $test1->value);
        self::assertSame('baar', $test2->value);
    }

    public async function testNestedEvent(): Awaitable<void> {
        $test = new Ref(vec[]);
        $d = new Dispatcher<ValueEvent>();

        $d->listen(async $_ ==> {
            $d->listen(async $_ ==> {
                $test->value[] = 'fired 1';
            });
            $d->listen(async $_ ==> {
                $test->value[] = 'fired 2';
            });
        });

        await $d->dispatch(new ValueEvent());
        self::assertSame(vec[], $test->value);
        await $d->dispatch(new ValueEvent());
        self::assertEquals(vec['fired 1', 'fired 2'], $test->value);
    }

    // The same callback registered several times, in one listen() call or
    // in separate calls, fires each time.
    public async function testDuplicateListenersWillFire(): Awaitable<void> {
        $counter = new Ref(0);
        $listener = async (ValueEvent $_) ==> {
            $counter->value++;
        };
        $d = new Dispatcher<ValueEvent>();
        $d->listen($listener);
        $d->listen($listener);
        $d->listen($listener, $listener);
        await $d->dispatch(new ValueEvent());

        self::assertEquals(4, $counter->value);
    }

    public function testGetListeners(): void {
        $d = new Dispatcher<ExampleEvent>();
        $d->listen(async $_ ==> {}, async $_ ==> {});
        $listeners = $d->getListeners();
        self::assertCount(2, $listeners);

        $d->listen(async $_ ==> {});
        $listeners = $d->getListeners();
        self::assertCount(3, $listeners);
    }

    // The halting half of Laravel's test, with closures in place of
    // container-resolved listener classes.
    public async function test_Listener_object_creation_is_lazy(
    ): Awaitable<void> {
        $test = new Ref(vec[]);
        $d = new Dispatcher<ValueEvent>();
        $d->listen(
            async $_ ==> {
                $test->value[] = 'handle-1';
                return 'resp-1';
            },
            async $_ ==> {
                $test->value[] = 'handle-2-falser';
                return false;
            },
            async $_ ==> {
                $test->value[] = 'handle-3';
            },
        );

        await $d->dispatch(new ValueEvent());

        self::assertEquals(vec['handle-1', 'handle-2-falser'], $test->value);

        $test->value = vec[];
        self::assertSame('resp-1', await $d->until(new ValueEvent()));

        self::assertEquals(vec['handle-1'], $test->value);
    }
}

final class ValueEvent {
    public function __construct(public string $value = '') {}
}

abstract class NamedEvent {
    public function __construct(public string $value) {}
}

final class FooEvent extends NamedEvent {}

final class BarEvent extends NamedEvent {}

interface DeferEvent {}

final class DeferTestEvent implements DeferEvent {}

final class ImmediateTestEvent implements DeferEvent {}

/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's fixture. */
interface SomeEventInterface {}

final class AnotherEvent implements SomeEventInterface {}

<<__EntryPoint>>
async function laravel_events_events_dispatcher_test(): Awaitable<void> {
    await (new EventsDispatcherTest())->run();
}
