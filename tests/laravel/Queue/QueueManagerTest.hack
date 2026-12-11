namespace Hacklar\Test\Laravel\Queue;

use type HH\Lib\Ref;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\{QueueManager, WorkerEvent};
use type Illuminate\Queue\Events\JobAttempted;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Queue/QueueManagerTest.php.
 *
 * Laravel's manager builds queue objects from config through connectors.
 * Here connections are registered with add() as transport factories, and
 * connection() takes the database the built-in transports use. The
 * built-in sync, discard (Laravel's null driver) and database connections
 * have no transport object: jobs on them run inline, are dropped, or are
 * rows of the jobs table, so connection() returns null for them and the
 * tests check the selected connection and lane instead of a SyncQueue.
 * whenJobRunsLongerThan listens on the typed worker event dispatcher that
 * useWorkerEvents supplies, where Laravel uses the application's events.
 * A Hack case covers ResolvesQueueRoutes over the manager's own routes.
 *
 * Left out:
 * - testCreatePayloadUsingDoesNotResolveTheDefaultConnection: job payloads
 *   are typed strings with no payload hooks.
 */
final class QueueManagerTest extends TestCase {
    // Hack addition: createPayloadUsing() registers the base queue's hook.
    public async function testCreatePayloadUsingAddsPayloadFields(
    ): Awaitable<void> {
        $manager = new QueueManager();
        $seen = new \HH\Lib\Ref(vec<?string>[]);
        $manager->createPayloadUsing(($_connection, $queue, $_payload) ==> {
            $seen->value[] = $queue;
            return dict['custom' => 'taylor'];
        });
        try {
            await (new QueueManagerTestQueue())->push('job', 'data');
        } finally {
            $manager->createPayloadUsing(null);
        }

        self::assertSame(vec['default'], $seen->value);
    }

    public async function testDefaultConnectionCanBeResolved(
    ): Awaitable<void> {
        $manager = new QueueManager('sync');

        self::assertNull($manager->connection(await self::database(), 'sync'));
        self::assertSame(tuple('sync', 'default'), $manager->select('sync'));
        self::assertSame('sync', $manager->getName());
    }

    public async function testOtherConnectionCanBeResolved(): Awaitable<void> {
        $manager = new QueueManager('sync');
        $opened = new Ref(vec[]);
        $manager->add('foo', ($_db, $lane, $shortPoll) ==> {
            $opened->value[] = tuple($lane, $shortPoll);
            return null;
        });

        $manager->connection(await self::database(), 'foo');

        self::assertSame(vec[tuple('default', false)], $opened->value);
        self::assertSame(tuple('foo', 'default'), $manager->select('foo'));
    }

    public async function testNullConnectionCanBeResolved(): Awaitable<void> {
        $manager = new QueueManager('discard');

        self::assertNull(
            $manager->connection(await self::database(), 'discard'),
        );
        self::assertSame(tuple('discard', 'default'), $manager->select());
    }

    public async function testEnumConnectionCanBeResolved(): Awaitable<void> {
        $manager = new QueueManager('sync');

        self::assertNull(
            $manager->connection(
                await self::database(),
                QueueConnectionName::Sync,
            ),
        );
        self::assertSame(
            tuple('sync', 'default'),
            $manager->select(QueueConnectionName::Sync),
        );
    }

    public async function testEnumConnectionCanBeChecked(): Awaitable<void> {
        $manager = new QueueManager('sync');

        self::assertFalse($manager->connected(QueueConnectionName::Sync));
        $manager->connection(await self::database(), QueueConnectionName::Sync);
        self::assertTrue($manager->connected(QueueConnectionName::Sync));
    }

    public function testResolvesQueueRoutesFromTheManagersRoutes(): void {
        $manager = new QueueManager('database');
        $manager->route('routed-job', 'high', 'redis');
        $routed = new \Hacklar\QueuedCommand(
            shape('name' => 'routed-job', 'payload' => ''),
        );
        $other = new \Hacklar\QueuedCommand(
            shape('name' => 'other-job', 'payload' => ''),
        );

        self::assertSame('high', $manager->resolveQueueFromQueueRoute($routed));
        self::assertSame(
            'redis',
            $manager->resolveConnectionFromQueueRoute($routed),
        );
        self::assertNull($manager->resolveQueueFromQueueRoute($other));
        self::assertNull($manager->resolveConnectionFromQueueRoute($other));
    }

    public function testSetDefaultDriverAcceptsBackedEnum(): void {
        $manager = new QueueManager('database');

        $manager->setDefaultDriver(QueueConnectionName::Sync);

        self::assertSame('sync', $manager->getDefaultDriver());
    }

    public async function testWhenJobRunsLongerThan(): Awaitable<void> {
        $events = new Dispatcher<WorkerEvent>();
        $manager = (new QueueManager())->useWorkerEvents($events);

        $called = new Ref(false);

        $manager->whenJobRunsLongerThan(1000, async ($_job, $_duration) ==> {
            $called->value = true;
        });

        $job = shape(
            'id' => '1',
            'name' => 'fake',
            'queue' => 'default',
            'attempts' => 1,
        );
        await $events->dispatch(new JobAttempted('sync', $job, null, 500.0));

        self::assertFalse($called->value);

        await $events->dispatch(new JobAttempted('sync', $job, null, 1500.0));

        self::assertTrue($called->value);
    }

    private static function database(
    ): Awaitable<\Illuminate\Database\Connection> {
        return
            \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:');
    }
}

enum QueueConnectionName: string as string {
    Sync = 'sync';
}

final class QueueManagerTestQueue extends \Illuminate\Queue\Queue {
    public function outbox(): \Hacklar\QueueOutbox {
        return (new \Illuminate\Queue\NullQueue())->outbox();
    }

    <<__Override>>
    public function newJob(
        \Hacklar\QueueJob $_reserved,
        string $_name,
        string $_queue,
        string $_connection,
        ?\Hacklar\QueuedCommand $_command,
        ?\Hacklar\JobPolicy $_policy,
    ): \Illuminate\Queue\Jobs\Job {
        throw new \LogicException('The test queue holds no jobs');
    }

    public async function publish(
        string $_id,
        string $_name,
        string $_payload,
        int $_at,
    ): Awaitable<void> {}

    public async function claim(): Awaitable<?\Hacklar\QueueJob> {
        return null;
    }

    public async function finish(
        \Hacklar\QueueJob $_job,
        ?int $_resumeAt,
    ): Awaitable<void> {}

    public async function status(): Awaitable<\Hacklar\QueueStatus> {
        return
            shape('ready' => 0, 'delayed' => 0, 'reserved' => 0, 'failed' => 0);
    }

    public async function failed(): Awaitable<vec<\HackCompat\RawRow>> {
        return vec[];
    }

    public async function retry(string $_id): Awaitable<bool> {
        return false;
    }
}

<<__EntryPoint>>
async function laravel_queue_queue_manager_test(): Awaitable<void> {
    await (new QueueManagerTest())->run();
}
