namespace Hacklar\Test\Laravel\Support;

use type Hacklar\JobQueue;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Database\Connection;
use type Illuminate\Queue\QueueManager;
use type Illuminate\Support\Facades\{Facade, Queue};
use type Illuminate\Support\Testing\Fakes\QueueFake;

/**
 * Port of laravel/framework tests/Support/SupportFacadesQueueTest.php.
 *
 * QueueFake intercepts the application's JobQueue rather than replacing
 * the queue manager, so the double queue manager is a real JobQueue over
 * an in-memory SQLite database: a job that is not faked lands in its
 * table. The facade root stays the QueueManager while faked, so the
 * "swaps the queue manager" cases check the active fake instead, and that
 * the fake stops intercepting afterwards. Jobs are named entries, and the
 * callbacks are async.
 */
final class SupportFacadesQueueTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Queue::clearResolvedInstance();
        Queue::setFacadeApplication(null);
    }

    private async function queue(): Awaitable<(JobQueue, Connection)> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
            ':memory:',
        );
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        $queue = new JobQueue($db);
        $queue->register(QueueJobStub::NAME, async $_payload ==> {});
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
                await (new QueueForStub())->pushJob($queue);

                Queue::assertPushed(QueueJobStub::NAME);
            });
            self::assertSame(0, await $queue->size());

            await (new QueueForStub())->pushJob($queue);
            self::assertSame(1, await $queue->size());
        } finally {
            await $db->close();
        }
    }

    public async function testFakeForSwapsQueueManager(): Awaitable<void> {
        list($_queue, $db) = await $this->queue();
        try {
            $manager = Queue::getFacadeRoot();
            await Queue::fakeFor(async () ==> {
                self::assertTrue(Queue::isFake());
            });
            self::assertFalse(Queue::isFake());
            self::assertSame($manager, Queue::getFacadeRoot());
        } finally {
            await $db->close();
        }
    }

    public async function testFakeExcept(): Awaitable<void> {
        list($queue, $db) = await $this->queue();
        try {
            $fake = Queue::fakeExcept(vec[QueueJobStub::NAME]);
            self::assertInstanceOf(QueueFake::class, $fake);
            self::assertTrue(Queue::isFake());

            await (new QueueForStub())->pushJob($queue);
            $fake->assertNothingPushed();
            $fake->stopIntercepting();
        } finally {
            await $db->close();
        }
    }

    public async function testFakeExceptFor(): Awaitable<void> {
        list($_queue, $db) = await $this->queue();
        try {
            await Queue::fakeExceptFor(
                async () ==> {
                    self::assertTrue(Queue::isFake());
                },
                vec[QueueJobStub::NAME],
            );
            self::assertFalse(Queue::isFake());
        } finally {
            await $db->close();
        }
    }

    public async function testFakeExceptForSwapsQueueManager(
    ): Awaitable<void> {
        list($_queue, $db) = await $this->queue();
        try {
            await Queue::fakeExceptFor(
                async () ==> {
                    self::assertTrue(Queue::isFake());
                },
                vec[],
            );
            self::assertFalse(Queue::isFake());
        } finally {
            await $db->close();
        }
    }

    public async function testFakeExceptForReturnValue(): Awaitable<void> {
        list($_queue, $db) = await $this->queue();
        try {
            $result = await Queue::fakeExceptFor(async () ==> 'test-result');
            self::assertSame('test-result', $result);
        } finally {
            await $db->close();
        }
    }

    public async function testFakeForReturnValue(): Awaitable<void> {
        list($_queue, $db) = await $this->queue();
        try {
            $result = await Queue::fakeFor(async () ==> 'test-result');
            self::assertSame('test-result', $result);
        } finally {
            await $db->close();
        }
    }
}

final class QueueJobStub {
    const string NAME = 'queue.job.stub';
}

final class QueueForStub {
    public async function pushJob(JobQueue $queue): Awaitable<void> {
        await $queue->push(QueueJobStub::NAME);
    }
}

<<__EntryPoint>>
async function laravel_support_facades_queue_test(): Awaitable<void> {
    await (new SupportFacadesQueueTest())->run();
}
