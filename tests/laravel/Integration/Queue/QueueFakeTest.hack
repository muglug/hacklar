namespace Hacklar\Test\Laravel\Integration\Queue;

use type Hacklar\JobQueue;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Database\Connection;
use type Illuminate\Queue\QueueManager;
use type Illuminate\Support\Facades\{Facade, Queue};
use type Illuminate\Support\Testing\Fakes\QueueFake;

/**
 * Port of laravel/framework tests/Integration/Queue/QueueFakeTest.php.
 *
 * QueueFake intercepts the application's JobQueue, so the application is a
 * container holding a JobQueue over an in-memory SQLite database (standing
 * in for the sync default connection). Jobs are named entries pushed onto
 * that queue, and the callbacks are async.
 */
final class QueueFakeTest extends TestCase {
    const string TEST_JOB = 'queue-fake-test-job';
    const string OTHER_TEST_JOB = 'queue-fake-other-test-job';

    <<__Override>>
    protected function tearDown(): void {
        Queue::clearResolvedInstance();
        Queue::setFacadeApplication(null);
    }

    private async function queue(): Awaitable<(JobQueue, Connection)> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        $queue = new JobQueue($db);
        $queue->register(self::TEST_JOB, async $_payload ==> {});
        $queue->register(self::OTHER_TEST_JOB, async $_payload ==> {});
        $container = new Container();
        $container->instance<JobQueue>($queue);
        $container->instance<QueueManager>(new QueueManager());
        Facade::setFacadeApplication($container);
        return tuple($queue, $db);
    }

    public async function testFakeFor(): Awaitable<void> {
        list($queue, $db) = await $this->queue();
        try {
            await Queue::fakeFor(async () ==> {
                await $queue->push(self::TEST_JOB);
                Queue::assertPushed(self::TEST_JOB);
            });
        } finally {
            await $db->close();
        }
    }

    public async function testFakeExceptFor(): Awaitable<void> {
        list($queue, $db) = await $this->queue();
        try {
            await Queue::fakeExceptFor(
                async () ==> {
                    await $queue->push(self::TEST_JOB);
                    await $queue->push(self::OTHER_TEST_JOB);

                    Queue::assertNotPushed(self::TEST_JOB);
                    Queue::assertPushed(self::OTHER_TEST_JOB);
                },
                vec[self::TEST_JOB],
            );
        } finally {
            await $db->close();
        }
    }

    public async function testFakeExcept(): Awaitable<void> {
        list($_queue, $db) = await $this->queue();
        try {
            $fake = Queue::fakeExcept(vec[self::TEST_JOB]);

            self::assertInstanceOf(QueueFake::class, $fake);
            $fake->stopIntercepting();
        } finally {
            await $db->close();
        }
    }

    public async function testFakeForReturnValue(): Awaitable<void> {
        list($_queue, $db) = await $this->queue();
        try {
            $result = await Queue::fakeFor(async () ==> 'test-value');

            self::assertSame('test-value', $result);
        } finally {
            await $db->close();
        }
    }

    public async function testFakeExceptForReturnValue(): Awaitable<void> {
        list($_queue, $db) = await $this->queue();
        try {
            $result =
                await Queue::fakeExceptFor(async () ==> 'test-value', vec[]);

            self::assertSame('test-value', $result);
        } finally {
            await $db->close();
        }
    }
}

<<__EntryPoint>>
async function laravel_integration_queue_queue_fake_test(): Awaitable<void> {
    await (new QueueFakeTest())->run();
}
