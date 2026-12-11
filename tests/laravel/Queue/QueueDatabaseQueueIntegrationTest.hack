namespace Hacklar\Test\Laravel\Queue;

use namespace HH\Lib\{C, Vec};
use type HH\Lib\Ref;
use type Hacklar\{JobQueue, ReleaseJob, Sql};
use type Illuminate\Database\Connection;
use type Illuminate\Database\Migrations\Migrator;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Queue/QueueDatabaseQueueIntegrationTest.php.
 *
 * Laravel's DatabaseQueue keeps jobs in a jobs table with queue,
 * reserved_at and available_at columns and exposes pop(). Here the
 * database connection is a Hacklar\JobQueue over the lara_jobs table in
 * an in-memory SQLite database: jobs are named handlers pushed with string
 * payloads, workOne() pops and runs the next one, and a job is reserved
 * while its handler runs. Laravel's tests seed rows directly; these push
 * jobs and check the rows, the handler's attempt and status() counts.
 * status() counts one queue, where Laravel's total sizes span them all.
 *
 * Left out:
 * - testJobIsNotFailedWhenReservingItThrowsAConcurrencyError,
 *   testJobIsFailedWhenReservingItThrowsAnotherError and
 *   testThatReservedAndExpiredJobsArePopped: they seed reserved rows and
 *   stub the reservation query; JobQueue owns its lease columns.
 * - testCustomPayloadIsExposedOnInspectedJob, testJobPayloadIsAvailableOnEvents,
 *   testPushIncludesBatchIdInPayloadForBatchableJob and the attribute and
 *   after-commit cases: payloads are opaque strings with no payload hooks,
 *   batch ids or queue attributes.
 * - testPendingJobs, testDelayedJobs, testReservedJobs and the all*Jobs
 *   cases: there is no InspectedJob listing; status() gives the counts.
 * - testBulkBatchPushesOntoDatabase's single-INSERT count: the batch is
 *   written inside a transaction, whose statements bypass the
 *   connection's beforeExecuting hooks, so only the rows are checked.
 *
 * Left out by name:
 * - Queue attributes on job classes and after-commit bulk pushes (payloads
 *   are opaque strings with no queue attributes):
 *   testPushUsesPropertiesDeclaredOnChildClassOverInheritedAttributes,
 *   testPushStillUsesAttributesDeclaredOnSameClassOverDefaultProperties,
 *   testDelayAttributeIsRespectedWhenBulkPushing,
 *   testBulkDefersAfterCommitJobsUntilTheTransactionCommits.
 * - Job inspection listings (JobQueue reports counts, not inspected job
 *   lists): testAllPendingJobs, testAllDelayedJobs, testAllReservedJobs.
 */
final class QueueDatabaseQueueIntegrationTest extends TestCase {
    // Hack addition: the Queue contract's pushOn and laterOn open the
    // connection's other queue.
    public async function testPushOnAndLaterOnTargetTheGivenQueue(
    ): Awaitable<void> {
        list($queue, $_db, $_handled) = await self::queue();
        await $queue->pushOn('reports', 'database.test', 'now');
        await $queue->laterOn('reports', 60, 'database.test', 'later');

        $reports = $queue->forRoute($queue->getConnectionName(), 'reports');
        self::assertSame(1, await $reports->pendingSize());
        self::assertSame(1, await $reports->delayedSize());
        self::assertSame(0, await $queue->size());
    }

    public async function testAvailableAndUnReservedJobsArePopped(
    ): Awaitable<void> {
        list($queue, $_db, $handled) = await self::queue();
        await $queue->push('database.test', 'mock_payload');

        self::assertTrue(await $queue->workOne());
        self::assertSame(vec['mock_payload'], $handled->value);
    }

    public async function testPoppedJobsIncrementAttempts(): Awaitable<void> {
        list($queue, $db, $handled) = await self::queue();
        await $queue->push('database.test', 'release');

        await $queue->workOne();

        self::assertSame(1, await self::attempts($db));
        await $db->execute(Sql::raw('UPDATE lara_jobs SET available = 0'));
        await $queue->workOne();
        self::assertSame(vec['release#1', 'release#2'], $handled->value);
    }

    public async function testThatQueueCanBeCleared(): Awaitable<void> {
        list($queue, $_db, $_handled) = await self::queue();
        await $queue->push('database.test', 'mock_payload');
        await $queue->push('database.test', 'mock_payload 2');

        self::assertSame(2, await $queue->clear());
        self::assertSame(0, (await $queue->status())['ready']);
    }

    public async function testUnavailableJobsAreNotPopped(): Awaitable<void> {
        list($queue, $_db, $handled) = await self::queue();
        await $queue->push('database.test', 'mock_payload', 60);

        self::assertFalse(await $queue->workOne());
        self::assertSame(vec[], $handled->value);
    }

    public async function testThatReservedJobsAreNotPopped(): Awaitable<void> {
        list($queue, $_db, $handled) = await self::queue();
        $nested = new Ref<?bool>(null);
        $queue->register('database.reserving', async $_payload ==> {
            $nested->value = await $queue->workOne();
        });
        await $queue->push('database.reserving', 'mock_payload');

        self::assertTrue(await $queue->workOne());
        self::assertFalse($nested->value);
        self::assertSame(vec[], $handled->value);
    }

    public async function testPushProperlyPushesJobOntoDatabase(
    ): Awaitable<void> {
        list($queue, $db, $_handled) = await self::queue();
        $before = \time();

        $id = await $queue->push('database.test', 'data');

        $row = C\onlyx(await self::rows($db));
        self::assertSame($id, $row['id']);
        self::assertSame('database.test', $row['name']);
        self::assertSame('data', $row['payload']);
        self::assertSame(0, $row['attempts']);
        self::assertGreaterThan($before - 1, $row['available']);
        self::assertLessThan(\time() + 1, $row['available']);
    }

    public async function testDelayedPushProperlyPushesJobOntoDatabase(
    ): Awaitable<void> {
        list($queue, $db, $_handled) = await self::queue();
        $before = \time();

        await $queue->push('database.test', 'data', 10);

        $row = C\onlyx(await self::rows($db));
        self::assertSame('database.test', $row['name']);
        self::assertSame('data', $row['payload']);
        self::assertSame(0, $row['attempts']);
        self::assertGreaterThan($before + 9, $row['available']);
        self::assertLessThan(\time() + 11, $row['available']);
    }

    public async function testBulkBatchPushesOntoDatabase(): Awaitable<void> {
        list($queue, $db, $_handled) = await self::queue();
        await $queue->bulk(vec[
            shape('name' => 'database.test', 'payload' => 'foo'),
            shape('name' => 'database.test', 'payload' => 'bar'),
        ]);

        $rows = await self::rows($db);
        self::assertCount(2, $rows);
        self::assertSame(
            vec['bar', 'foo'],
            Vec\sort(Vec\map($rows, $row ==> $row['payload'])),
        );
        foreach ($rows as $row)
            self::assertSame(0, $row['attempts']);
    }

    public async function testTotalSize(): Awaitable<void> {
        list($queue, $_db, $_handled) = await self::queue();
        await self::seedJobsInEveryState($queue, async () ==> {
            $status = await $queue->status();
            self::assertSame(
                3,
                $status['ready'] + $status['delayed'] + $status['reserved'],
            );
        });
    }

    public async function testTotalPendingSize(): Awaitable<void> {
        list($queue, $_db, $_handled) = await self::queue();
        await self::seedJobsInEveryState($queue, async () ==> {
            self::assertSame(1, (await $queue->status())['ready']);
        });
    }

    public async function testTotalDelayedSize(): Awaitable<void> {
        list($queue, $_db, $_handled) = await self::queue();
        await self::seedJobsInEveryState($queue, async () ==> {
            self::assertSame(1, (await $queue->status())['delayed']);
        });
    }

    public async function testTotalReservedSize(): Awaitable<void> {
        list($queue, $_db, $_handled) = await self::queue();
        await self::seedJobsInEveryState($queue, async () ==> {
            self::assertSame(1, (await $queue->status())['reserved']);
        });
    }

    // Seeds a delayed job, then runs $check while one job is reserved by
    // its running handler and another is pending.
    private static async function seedJobsInEveryState(
        JobQueue $queue,
        (function(): Awaitable<void>) $check,
    ): Awaitable<void> {
        $checked = new Ref(false);
        $queue->register('database.check', async $_payload ==> {
            await $queue->push('database.test', 'pending');
            await $check();
            $checked->value = true;
        });
        await $queue->push('database.test', 'delayed', 60);
        await $queue->push('database.check', 'reserved');

        await $queue->workOne();

        self::assertTrue($checked->value);
    }

    // A job queue on an in-memory SQLite database whose database.test job
    // records its payload, and releases itself once when the payload is
    // "release", recording the attempt number.
    private static async function queue(
    ): Awaitable<(JobQueue, Connection, Ref<vec<string>>)> {
        $db = await \App\connect(null, ':memory:');
        await Migrator::run($db, \App\migrations($db->dialect()));
        $queue = new JobQueue($db);
        $handled = new Ref<vec<string>>(vec[]);
        $queue->manage(
            'database.test',
            async ($attempt, $payload) ==> {
                if ($payload !== 'release') {
                    $handled->value[] = $payload;
                    return;
                }
                $handled->value[] = $payload.'#'.(string)$attempt->number;
                if ($attempt->number === 1) throw new ReleaseJob(0);
            },
            $_ ==> shape(),
        );
        return tuple($queue, $db, $handled);
    }

    private static async function rows(Connection $db): Awaitable<vec<shape(
        'id' => string,
        'name' => string,
        'payload' => string,
        'available' => int,
        'attempts' => int,
    )>> {
        $rows = (
            await $db->execute(Sql::raw(
                'SELECT id, name, payload, available, attempts FROM lara_jobs',
            ))
        )['rows'];
        return Vec\map(
            $rows,
            $row ==> shape(
                'id' => (string)($row['id'] ?? ''),
                'name' => (string)($row['name'] ?? ''),
                'payload' => (string)($row['payload'] ?? ''),
                'available' => \Hacklar\Value::integer($row['available'] ?? 0),
                'attempts' => \Hacklar\Value::integer($row['attempts'] ?? 0),
            ),
        );
    }

    private static async function attempts(Connection $db): Awaitable<int> {
        return C\onlyx(await self::rows($db))['attempts'];
    }
}

<<__EntryPoint>>
async function laravel_queue_queue_database_queue_integration_test(
): Awaitable<void> {
    await (new QueueDatabaseQueueIntegrationTest())->run();
}
