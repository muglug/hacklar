namespace Hacklar\Test\Laravel\Integration\Console\Scheduling;

use type Hacklar\Test\Laravel\Console\Scheduling\FakeEventMutex;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Console\Scheduling\{CallbackEvent, Event, EventMutex};
use type Illuminate\Container\Container;
use type Illuminate\Support\Stringable;

/**
 * Port of laravel/framework tests/Integration/Console/Scheduling/CallbackEventTest.php.
 *
 * Callbacks are async closures, run() takes a container, and lifecycle
 * callbacks receive the event. Laravel's onSuccess() also accepts a
 * callback taking the output; the typed equivalent is
 * onSuccessWithOutput(), whose callback takes the event and the output,
 * and testOutputCallbackCanReceiveEvent uses it. Nothing is left out.
 */
final class CallbackEventTest extends TestCase {
    private EventMutex $mutex;
    private Container $app;

    public function __construct() {
        $this->mutex = new FakeEventMutex();
        $this->app = new Container();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->mutex = new FakeEventMutex();
        $this->app = new Container();
    }

    private function trackedEvent(
        (function(): Awaitable<mixed>) $callback,
        Ref<?bool> $success,
    ): CallbackEvent {
        return (new CallbackEvent($this->mutex, $callback))
            ->onSuccess(async $_ ==> {
                $success->value = true;
            })
            ->onFailure(async $_ ==> {
                $success->value = false;
            });
    }

    public async function testDefaultResultIsSuccess(): Awaitable<void> {
        $success = new Ref<?bool>(null);

        $event = $this->trackedEvent(async () ==> null, $success);

        await $event->run($this->app);

        self::assertTrue($success->value);
    }

    public async function testFalseResponseIsFailure(): Awaitable<void> {
        $success = new Ref<?bool>(null);

        $event = $this->trackedEvent(async () ==> false, $success);

        await $event->run($this->app);

        self::assertFalse($success->value);
    }

    public async function testExceptionIsFailure(): Awaitable<void> {
        $success = new Ref<?bool>(null);

        $event = $this->trackedEvent(
            async () ==> {
                throw new \Exception();
            },
            $success,
        );

        try {
            await $event->run($this->app);
        } catch (\Exception $_) {
        }

        self::assertFalse($success->value);
    }

    public async function testExceptionBubbles(): Awaitable<void> {
        $event = new CallbackEvent(
            $this->mutex,
            async () ==> {
                throw new \Exception();
            },
        );

        await self::assertThrowsAsync(
            \Exception::class,
            () ==> $event->run($this->app),
        );
    }

    public async function testExceptionIsNotRethrownOnSubsequentRuns(
    ): Awaitable<void> {
        $runs = new Ref(0);
        $success = new Ref<?bool>(null);

        $event = $this->trackedEvent(
            async () ==> {
                $runs->value++;
                if ($runs->value === 1) {
                    throw new \Exception('First run failed.');
                }
                return null;
            },
            $success,
        );

        try {
            await $event->run($this->app);
        } catch (\Exception $_) {
        }

        self::assertFalse($success->value);

        await $event->run($this->app);

        self::assertSame(2, $runs->value);
        self::assertTrue($success->value);
    }

    public async function testOnSuccessCallbackCanReceiveEvent(
    ): Awaitable<void> {
        $callbackEvent = new Ref<?Event>(null);

        $event = (new CallbackEvent($this->mutex, async () ==> null))
            ->onSuccess(async $event ==> {
                $callbackEvent->value = $event;
            });

        await $event->run($this->app);

        self::assertSame($event, $callbackEvent->value);
    }

    public async function testOnFailureCallbackCanReceiveEvent(
    ): Awaitable<void> {
        $callbackEvent = new Ref<?Event>(null);

        $event = (new CallbackEvent($this->mutex, async () ==> false))
            ->onFailure(async $event ==> {
                $callbackEvent->value = $event;
            });

        await $event->run($this->app);

        self::assertSame($event, $callbackEvent->value);
    }

    public async function testOutputCallbackCanReceiveEvent(): Awaitable<void> {
        $callbackEvent = new Ref<?Event>(null);
        $outputValue = new Ref<?string>(null);

        $event = (new CallbackEvent($this->mutex, async () ==> null))
            ->onSuccessWithOutput(async (Event $event, Stringable $output) ==> {
                $callbackEvent->value = $event;
                $outputValue->value = $output->toString();
            });

        await $event->run($this->app);

        self::assertSame($event, $callbackEvent->value);
        self::assertSame('', $outputValue->value);
    }
}

<<__EntryPoint>>
async function laravel_integration_console_scheduling_callback_event_test(
): Awaitable<void> {
    await (new CallbackEventTest())->run();
}
