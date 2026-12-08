namespace Hacklar\Test\Laravel\Queue;

use namespace HH\Lib\{IO, Vec};
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Bus\{BatchFactory, DatabaseBatchRepository, PendingBatch};
use type Illuminate\Console\{Application as Artisan, OutputStyle};
use type Illuminate\Container\Container;
use type Illuminate\Queue\Console\PruneBatchesCommand;

/**
 * Port of laravel/framework tests/Queue/PruneBatchesCommandTest.php.
 *
 * The DatabaseBatchRepository double becomes a real repository over the
 * job_batches migration in an in-memory SQLite database, holding a
 * finished, an unfinished and a cancelled batch created an hour ago; each
 * test checks which batches the option pruned where Laravel checks that
 * pruneUnfinished or pruneCancelled was called. The command is given the
 * repository and runs through the console application.
 */
final class PruneBatchesCommandTest extends TestCase {
    public async function testAllowPruningAllUnfinishedBatches(
    ): Awaitable<void> {
        list($repository, $ids) = await self::repository();

        await self::runCommand($repository, vec['--unfinished=0']);

        self::assertSame(
            Vec\sort(vec[$ids['finished'] ?? '', $ids['cancelled'] ?? '']),
            Vec\sort(
                Vec\map(
                    await $repository->get(10, null),
                    $batch ==> $batch->id,
                ),
            ),
        );
    }

    public async function testAllowPruningAllCancelledBatches(
    ): Awaitable<void> {
        list($repository, $ids) = await self::repository();

        await self::runCommand($repository, vec['--cancelled=0']);

        self::assertSame(
            Vec\sort(vec[$ids['finished'] ?? '', $ids['unfinished'] ?? '']),
            Vec\sort(
                Vec\map(
                    await $repository->get(10, null),
                    $batch ==> $batch->id,
                ),
            ),
        );
    }

    private static async function runCommand(
        DatabaseBatchRepository $repository,
        vec<string> $arguments,
    ): Awaitable<void> {
        $artisan = new Artisan();
        (new PruneBatchesCommand($repository))->register($artisan);
        self::assertSame(
            0,
            await $artisan->run(
                Vec\concat(vec['queue:prune-batches'], $arguments),
                OutputStyle::scripted(
                    new IO\MemoryHandle(),
                    new IO\MemoryHandle(),
                    new IO\MemoryHandle(),
                    false,
                ),
            ),
        );
    }

    // A repository holding a finished, an unfinished and a cancelled batch,
    // each created an hour ago, and their IDs.
    private static async function repository(
    ): Awaitable<(DatabaseBatchRepository, dict<string, string>)> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
            ':memory:',
        );
        foreach (\App\Migrations\m_052_job_batches($db->dialect()) as $sql)
            await $db->execute($sql);
        $repository = new DatabaseBatchRepository(
            new BatchFactory(($_connection, $_queue) ==> {
                throw new \RuntimeException('No jobs are queued');
            }),
            $db,
            'job_batches',
        );
        $ids = dict[];
        foreach (vec['finished', 'unfinished', 'cancelled'] as $name) {
            $batch = await $repository->store(
                new PendingBatch(new Container(), vec[]),
            );
            $ids[$name] = $batch->id;
        }
        await $repository->markAsFinished($ids['finished']);
        await $repository->cancel($ids['cancelled']);
        await $db->execute(
            Sql::raw('UPDATE job_batches SET created_at = ')
                ->then(Sql::value(\time() - 3600)),
        );
        return tuple($repository, $ids);
    }
}

<<__EntryPoint>>
async function laravel_prune_batches_command_test(): Awaitable<void> {
    await (new PruneBatchesCommandTest())->run();
}
