namespace Hacklar\Test\Laravel\Integration\Events;

use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Events\Dispatcher;

/**
 * Port of laravel/framework tests/Integration/Events/DeferEventsTest.php.
 *
 * Events are typed, so the 'foo' string event with a ['bar'] payload is a
 * DeferEventsTestFoo event carrying 'bar', and $_SERVER is a Ref the
 * listener writes. A typed dispatcher stands in for the Event facade.
 *
 * Left out: testDeferModelEvents, testDeferMultipleModelEvents and
 * testDeferSpecificModelEvents (Eloquent model events fired through
 * fireModelEvent(), which belong to the Database port).
 */
final class DeferEventsTest extends TestCase {
    public async function testDeferEvents(): Awaitable<void> {
        $test = new Ref<?string>(null);
        $events = new Dispatcher<DeferEventsTestFoo>();
        $events->listen(async ($foo) ==> {
            $test->value = $foo->value;
        });

        $response = await $events->defer(async () ==> {
            await $events->dispatch(new DeferEventsTestFoo('bar'));
            self::assertNull($test->value);
            return 'callback_result';
        });

        self::assertSame('callback_result', $response);
        self::assertSame('bar', $test->value);
    }
}

final class DeferEventsTestFoo {
    public function __construct(public string $value) {}
}

<<__EntryPoint>>
async function laravel_integration_events_defer_events_test(): Awaitable<void> {
    await (new DeferEventsTest())->run();
}
