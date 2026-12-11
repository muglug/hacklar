namespace Hacklar\Test\Laravel\Integration\Queue;

use type Hacklar\QueuedCommand;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Support\Facades\Facade;
use type Illuminate\Contracts\Queue\{PreparesForDispatch, ShouldQueue};
use type Illuminate\Support\Facades\Bus;

/**
 * Port of laravel/framework tests/Integration/Queue/PreparesForDispatchTest.php.
 *
 * A Dispatchable job is sent as a bus command, so the cases fake the bus
 * (Laravel fakes the queue the bus pushes to) and assert on the command
 * name. Laravel's void prepareForDispatch() is one that returns true.
 */
final class PreparesForDispatchTest extends TestCase {
    <<__Override>>
    protected function setUp(): void {
        Container::setInstance(new Container());
    }

    <<__Override>>
    protected function tearDown(): void {
        Facade::clearResolvedInstances();
        Container::setInstance(new Container());
    }

    public async function test_does_not_dispatch_when_prepare_returns_false(
    ): Awaitable<void> {
        Bus::fake();

        await (new PreparesForDispatchFalseJob())->dispatch()->dispatch();

        Bus::assertNotDispatched(PreparesForDispatchFalseJob::NAME);
    }

    public async function test_dispatches_when_prepare_returns_void(
    ): Awaitable<void> {
        Bus::fake();
        PreparesForDispatchVoidJob::$ran = false;

        await (new PreparesForDispatchVoidJob())->dispatch()->dispatch();

        self::assertTrue(PreparesForDispatchVoidJob::$ran);
        Bus::assertDispatched(PreparesForDispatchVoidJob::NAME);
    }
}

final class PreparesForDispatchFalseJob
    implements PreparesForDispatch, ShouldQueue {
    use \Illuminate\Foundation\Bus\Dispatchable;

    const string NAME = 'prepares.false';

    public function prepareForDispatch(): bool {
        return false;
    }

    public function toQueuedCommand(): QueuedCommand {
        return new QueuedCommand(shape('name' => self::NAME, 'payload' => ''));
    }
}

final class PreparesForDispatchVoidJob
    implements PreparesForDispatch, ShouldQueue {
    use \Illuminate\Foundation\Bus\Dispatchable;

    const string NAME = 'prepares.void';
    public static bool $ran = false;

    public function prepareForDispatch(): bool {
        self::$ran = true;
        return true;
    }

    public function toQueuedCommand(): QueuedCommand {
        return new QueuedCommand(shape('name' => self::NAME, 'payload' => ''));
    }
}

<<__EntryPoint>>
async function laravel_integration_queue_prepares_for_dispatch_test(
): Awaitable<void> {
    await (new PreparesForDispatchTest())->run();
}
