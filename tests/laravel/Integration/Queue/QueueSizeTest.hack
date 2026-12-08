namespace Hacklar\Test\Laravel\Integration\Queue;

use type Hacklar\JobQueue;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Queue\QueueManager;
use type Illuminate\Support\Facades\{Facade, Queue};

/**
 * Port of laravel/framework tests/Integration/Queue/QueueSizeTest.php.
 *
 * As in QueueFakeTest, the application is a container holding a JobQueue
 * over an in-memory SQLite database, and jobs are named entries; Laravel's
 * dispatch($job)->onQueue('Q2') pushes onto the Q2 queue.
 */
final class QueueSizeTest extends TestCase {
    const string TEST_JOB_1 = 'queue-size-test-job-1';
    const string TEST_JOB_2 = 'queue-size-test-job-2';

    <<__Override>>
    protected function tearDown(): void {
        Queue::clearResolvedInstance();
        Queue::setFacadeApplication(null);
    }

    public async function test_queue_size(): Awaitable<void> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        try {
            await \Illuminate\Database\Migrations\Migrator::run(
                $db,
                \App\migrations(),
            );
            $queue = new JobQueue($db);
            $queue->register(self::TEST_JOB_1, async $_payload ==> {});
            $queue->register(self::TEST_JOB_2, async $_payload ==> {});
            $container = new Container();
            $container->instance<JobQueue>($queue);
            $container->instance<QueueManager>(new QueueManager());
            Facade::setFacadeApplication($container);

            $fake = Queue::fake();
            self::assertSame(0, Queue::size());
            self::assertSame(0, Queue::size('Q2'));

            await $fake->push(self::TEST_JOB_1);
            await $fake->push(self::TEST_JOB_2);
            await $fake->push(self::TEST_JOB_1, '', 'Q2');

            self::assertSame(2, Queue::size());
            self::assertSame(1, Queue::size('Q2'));
        } finally {
            await $db->close();
        }
    }
}

<<__EntryPoint>>
async function laravel_integration_queue_queue_size_test(): Awaitable<void> {
    await (new QueueSizeTest())->run();
}
