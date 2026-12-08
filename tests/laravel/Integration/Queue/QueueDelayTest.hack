namespace Hacklar\Test\Laravel\Integration\Queue;

use type Hacklar\QueuedCommand;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Foundation\Bus\PendingDispatch;
use type Illuminate\Support\Facades\{Bus, Facade};

/**
 * Port of laravel/framework tests/Integration/Queue/QueueDelayTest.php.
 *
 * Jobs are bus commands: TestJob is a QueuedCommand delayed 60 seconds,
 * and dispatch($job) is a PendingDispatch sent with dispatch(). The bus is
 * faked, where Laravel fakes the queue, since dispatch() goes through the
 * Bus facade.
 */
final class QueueDelayTest extends TestCase {
    const string TEST_JOB = 'queue-delay-test-job';

    <<__Override>>
    protected function setUp(): void {
        Container::setInstance(new Container());
    }

    <<__Override>>
    protected function tearDown(): void {
        Facade::clearResolvedInstances();
        Container::setInstance(new Container());
    }

    public async function test_queue_delay(): Awaitable<void> {
        Bus::fake();
        $job = self::testJob();
        await (new PendingDispatch($job))->dispatch();
        self::assertSame(60, $job->delay);
    }

    public async function test_queue_without_delay(): Awaitable<void> {
        Bus::fake();
        $job = self::testJob();
        await (new PendingDispatch($job->withoutDelay()))->dispatch();
        self::assertSame(0, $job->delay);
    }

    public async function test_pending_dispatch_without_delay(
    ): Awaitable<void> {
        Bus::fake();
        $job = self::testJob();
        await (new PendingDispatch($job))->withoutDelay()->dispatch();
        self::assertSame(0, $job->delay);
    }

    private static function testJob(): QueuedCommand {
        return (
            new QueuedCommand(shape('name' => self::TEST_JOB, 'payload' => ''))
        )->delay(60);
    }
}

<<__EntryPoint>>
async function laravel_integration_queue_queue_delay_test(): Awaitable<void> {
    await (new QueueDelayTest())->run();
}
