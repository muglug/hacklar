namespace Hacklar\Test\Laravel\Queue;

use namespace HH\Lib\{Str, Vec};
use type HH\Lib\Ref;
use type Hacklar\{ImmediateQueue, JobQueue};
use type Illuminate\Database\Connection;
use type Illuminate\Database\Migrations\Migrator;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\WorkerEvent;
use type Illuminate\Queue\Events\{JobAttempted, JobProcessed};
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Queue/QueueSyncQueueTest.php.
 *
 * Laravel's SyncQueue is a queue object that runs each pushed job at
 * once. Here it is a Hacklar\JobQueue opened on the sync connection
 * (ImmediateQueue::SYNC): jobs are named handlers with string payloads,
 * and delivery events go to the typed worker dispatcher passed to
 * withDeliveryEvents. Laravel's after-commit jobs register transaction
 * callbacks; here a job enqueued inside a transaction runs when it
 * commits and is dropped when it rolls back, which the transaction cases
 * check directly instead of through a mocked transaction manager.
 *
 * Left out:
 * - testFailedJobHasAccessToJobInstance and testCreatesPayloadObject:
 *   payloads are typed strings with no createPayloadUsing hooks.
 * - testItAddsATransactionCallbackForInterfaceBasedAfterCommitJobs and
 *   testItAddsATransactionCallbackForInterfaceBasedAfterCommitUniqueJobs:
 *   there is no ShouldQueueAfterCommit interface; every job enqueued in a
 *   transaction waits for its commit, as the two cases above check.
 */
final class QueueSyncQueueTest extends TestCase {
    public async function testPushShouldFireJobInstantly(): Awaitable<void> {
        list($sync, $_db, $_events) = await self::sync();
        $handled = new Ref<vec<string>>(vec[]);
        $sync->register('sync.test', async $payload ==> {
            $handled->value[] = $payload;
        });

        await $sync->push(
            'sync.test',
            \json_encode(dict['foo' => 'bar']) as string,
        );

        self::assertSame(vec['{"foo":"bar"}'], $handled->value);
    }

    public async function testFailedJobGetsHandledWhenAnExceptionIsThrown(
    ): Awaitable<void> {
        list($sync, $_db, $dispatched) = await self::sync();
        $failed = new Ref(false);
        $sync->manage(
            'sync.failing',
            async ($_attempt, $_payload) ==> {
                throw new \Exception('failed');
            },
            $_ ==> shape(),
            async ($_attempt, $_payload, $_failure) ==> {
                $failed->value = true;
            },
        );

        $thrown = false;
        try {
            await $sync->push('sync.failing', '{"foo":"bar"}');
        } catch (\Exception $_) {
            $thrown = true;
            self::assertTrue($failed->value);
        }

        self::assertTrue($thrown);
        self::assertSame(
            vec[
                'JobProcessing',
                'JobExceptionOccurred',
                'JobFailed',
                'JobAttempted',
            ],
            Vec\map(
                $dispatched->value,
                $event ==> Str\strip_prefix(
                    \get_class($event),
                    'Illuminate\\Queue\\Events\\',
                ),
            ),
        );
    }

    public async function testDurationIsPassedToJobEvents(): Awaitable<void> {
        list($sync, $_db, $dispatched) = await self::sync();
        $sync->register('sync.test', async $_payload ==> {});

        await $sync->push('sync.test', '{"foo":"bar"}');

        $processed = Vec\filter($dispatched->value, $e ==> $e is JobProcessed);
        $attempted = Vec\filter($dispatched->value, $e ==> $e is JobAttempted);
        self::assertCount(1, $processed);
        self::assertCount(1, $attempted);
        self::assertTrue(($processed[0] as JobProcessed)->duration is float);
        $attempted = $attempted[0] as JobAttempted;
        self::assertTrue($attempted->duration is float);
        self::assertTrue($attempted->successful());
    }

    public async function testItAddsATransactionCallbackForAfterCommitJobs(
    ): Awaitable<void> {
        list($sync, $db, $_events) = await self::sync();
        $handled = new Ref<vec<string>>(vec[]);
        $sync->register('sync.after-commit', async $payload ==> {
            $handled->value[] = $payload;
        });

        await $db->transaction(async $tx ==> {
            await $sync->enqueue($tx, 'sync.after-commit', 'committed', 0);
            self::assertSame(vec[], $handled->value);
        });

        self::assertSame(vec['committed'], $handled->value);
    }

    public async function testItAddsATransactionCallbackForAfterCommitUniqueJobs(
    ): Awaitable<void> {
        list($sync, $db, $_events) = await self::sync();
        $handled = new Ref<vec<string>>(vec[]);
        $sync->register('sync.after-commit', async $payload ==> {
            $handled->value[] = $payload;
        });

        try {
            await $db->transaction(async $tx ==> {
                await $sync->enqueue(
                    $tx,
                    'sync.after-commit',
                    'rolled-back',
                    0,
                );
                throw new \DomainException('roll back');
            });
        } catch (\DomainException $_) {
        }

        self::assertSame(vec[], $handled->value);
    }

    // A sync job queue on an in-memory SQLite database, with the delivery
    // events it dispatched.
    private static async function sync(
    ): Awaitable<(JobQueue, Connection, Ref<vec<WorkerEvent>>)> {
        $db = await \App\connect(null, ':memory:');
        await Migrator::run($db, \App\migrations($db->dialect()));
        $events = new Dispatcher<WorkerEvent>();
        $dispatched = new Ref<vec<WorkerEvent>>(vec[]);
        $events->listen(async $event ==> {
            $dispatched->value[] = $event;
        });
        $sync = (new JobQueue($db, null, null, ImmediateQueue::SYNC))
            ->withDeliveryEvents($events);
        return tuple($sync, $db, $dispatched);
    }
}

<<__EntryPoint>>
async function laravel_queue_queue_sync_queue_test(): Awaitable<void> {
    await (new QueueSyncQueueTest())->run();
}
