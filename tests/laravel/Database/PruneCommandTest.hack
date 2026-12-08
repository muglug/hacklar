namespace Hacklar\Test\Laravel\Database;

use namespace HH\Lib\Vec;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Database\DatabaseConsoleEvent;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Console\{PrunableModel, PruneCommand};
use type Illuminate\Database\Events\{
    ModelPruningFinished,
    ModelPruningStarting,
    ModelsPruned,
};
use type Illuminate\Support\Testing\Fakes\EventFake;

/**
 * Port of laravel/framework tests/Database/PruneCommandTest.php.
 *
 * Laravel finds models using Prunable or MassPrunable by reflection; here
 * each prunable model is registered with the command as its pruning, so
 * the fixture models are PrunableModel records over a real in-memory
 * table: a prunable row has value >= 3, as in the fixtures' prunable()
 * queries, and pruning deletes them in chunks. Soft deletes are a
 * deleted_at filter in the records.
 *
 * Left out:
 * - testNonPrunableTest, testNonPrunableTestWithATrait and
 *   testNonModelFilesAreIgnoredTest: only registered prunable models are
 *   pruned; there are no files to scan.
 */
final class PruneCommandTest extends TestCase {
    const string MODEL =
        'Illuminate\\Tests\\Database\\Fixtures\\Pruning\\Models\\PrunableTestModelWithPrunableRecords';
    const string EMPTY_MODEL =
        'Illuminate\\Tests\\Database\\Fixtures\\Pruning\\Models\\PrunableTestModelWithoutPrunableRecords';
    const string SOFT_MODEL =
        'Illuminate\\Tests\\Database\\Fixtures\\Pruning\\Models\\PrunableTestSoftDeletedModelWithPrunableRecords';

    private static async function table(
        int $rows,
        bool $softDeletes = false,
    ): Awaitable<Connection> {
        $db = await SQLiteConnector::connect(':memory:');
        await $db->statement(Sql::raw(
            'CREATE TABLE prunables (value INTEGER, deleted_at DATETIME)',
        ));
        for ($value = 1; $value <= $rows; $value++)
            await $db->statement(
                Sql::raw('INSERT INTO prunables (value, deleted_at) VALUES (')
                    ->then(Sql::integer($value))
                    ->then(Sql::raw(', '))
                    ->then(
                        $softDeletes && $value % 2 === 0
                            ? Sql::value('2021-12-01 00:00:00')
                            : Sql::raw('NULL'),
                    )
                    ->then(Sql::raw(')')),
            );
        return $db;
    }

    private static function where(bool $softDeletes): Sql {
        return $softDeletes
            ? Sql::raw(' WHERE deleted_at IS NOT NULL')
            : Sql::raw(' WHERE value >= 3');
    }

    // A model whose prunable records are those where() selects.
    private static function prunable(
        Connection $db,
        bool $softDeletes = false,
    ): PrunableModel {
        $count = async () ==> \Hacklar\Value::integer(
            (
                await $db->select(
                    Sql::raw('SELECT COUNT(*) AS n FROM prunables')
                        ->then(self::where($softDeletes)),
                )
            )[0]['n'] ??
                null,
        );
        return shape(
            'prune' => async (int $chunk, $pruned) ==> {
                $total = 0;
                while (true) {
                    $deleted = await $db->affectingStatement(
                        Sql::raw(
                            'DELETE FROM prunables WHERE rowid IN (SELECT rowid FROM prunables',
                        )
                            ->then(self::where($softDeletes))
                            ->then(Sql::raw(' LIMIT '))
                            ->then(Sql::integer($chunk))
                            ->then(Sql::raw(')')),
                    );
                    if ($deleted === 0) break;
                    $total += $deleted;
                    await $pruned($total);
                }
                return $total;
            },
            'count' => $count,
        );
    }

    private static function artisan(
        dict<string, PrunableModel> $models,
        ?EventFake<DatabaseConsoleEvent> $events = null,
    ): Artisan {
        $artisan = new Artisan();
        (new PruneCommand($models, $events))->register($artisan);
        return $artisan;
    }

    private static async function rows(Connection $db): Awaitable<int> {
        return \Hacklar\Value::integer(
            (
                await $db->select(
                    Sql::raw('SELECT COUNT(*) AS n FROM prunables'),
                )
            )[0]['n'] ??
                null,
        );
    }

    public async function testPrunableModelAndExceptWithEachOther(
    ): Awaitable<void> {
        $db = await self::table(0);
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> run_artisan(
                self::artisan(dict[self::MODEL => self::prunable($db)]),
                vec[
                    'model:prune',
                    '--model='.self::MODEL,
                    '--except='.self::MODEL,
                ],
            ),
            'The --model and --except options cannot be combined.',
        );
    }

    public async function testPrunableModelWithPrunableRecords(
    ): Awaitable<void> {
        $db = await self::table(32);
        list($_, $output) = await run_artisan(
            self::artisan(dict[self::MODEL => self::prunable($db)]),
            vec['model:prune', '--model='.self::MODEL, '--chunk=10'],
        );
        self::assertStringContainsString(self::MODEL, $output);
        self::assertStringContainsString('10 records', $output);
        self::assertStringContainsString('20 records', $output);
        self::assertStringContainsString('30 records', $output);
        self::assertSame(2, await self::rows($db));
    }

    public async function testPrunableTestModelWithoutPrunableRecords(
    ): Awaitable<void> {
        $db = await self::table(2);
        list($_, $output) = await run_artisan(
            self::artisan(dict[self::EMPTY_MODEL => self::prunable($db)]),
            vec['model:prune', '--model='.self::EMPTY_MODEL],
        );
        self::assertStringContainsString(
            'No prunable ['.self::EMPTY_MODEL.'] records found.',
            $output,
        );
    }

    public async function testPrunableSoftDeletedModelWithPrunableRecords(
    ): Awaitable<void> {
        $db = await self::table(4, true);
        list($_, $output) = await run_artisan(
            self::artisan(dict[self::SOFT_MODEL => self::prunable($db, true)]),
            vec['model:prune', '--model='.self::SOFT_MODEL],
        );
        self::assertStringContainsString(self::SOFT_MODEL, $output);
        self::assertStringContainsString('2 records', $output);
        self::assertSame(2, await self::rows($db));
    }

    public async function testTheCommandMayBePretended(): Awaitable<void> {
        $db = await self::table(5);
        list($_, $output) = await run_artisan(
            self::artisan(dict[self::MODEL => self::prunable($db)]),
            vec['model:prune', '--model='.self::MODEL, '--pretend'],
        );
        self::assertStringContainsString(
            '3 ['.self::MODEL.'] records will be pruned.',
            $output,
        );
        self::assertSame(5, await self::rows($db));
    }

    public async function testTheCommandMayBePretendedOnSoftDeletedModel(
    ): Awaitable<void> {
        $db = await self::table(4, true);
        list($_, $output) = await run_artisan(
            self::artisan(dict[self::SOFT_MODEL => self::prunable($db, true)]),
            vec['model:prune', '--model='.self::SOFT_MODEL, '--pretend'],
        );
        self::assertStringContainsString(
            '2 ['.self::SOFT_MODEL.'] records will be pruned.',
            $output,
        );
        self::assertSame(4, await self::rows($db));
    }

    public async function testTheCommandDispatchesEvents(): Awaitable<void> {
        $db = await self::table(22);
        $events = new EventFake<DatabaseConsoleEvent>();
        await run_artisan(
            self::artisan(dict[self::MODEL => self::prunable($db)], $events),
            vec['model:prune', '--model='.self::MODEL, '--chunk=10'],
        );
        $recorded = $events->recorded();
        self::assertSame(
            vec[
                ModelPruningStarting::class,
                ModelsPruned::class,
                ModelsPruned::class,
                ModelPruningFinished::class,
            ],
            Vec\map($recorded, $event ==> \get_class($event)),
        );
        $starting = $recorded[0] as ModelPruningStarting;
        $finished = $recorded[3] as ModelPruningFinished;
        self::assertSame(vec[self::MODEL], $starting->models);
        self::assertSame(vec[self::MODEL], $finished->models);
    }

    // Added: --except leaves the named models out.
    public async function testExceptLeavesModelsOut(): Awaitable<void> {
        $db = await self::table(5);
        list($_, $output) = await run_artisan(
            self::artisan(dict[self::MODEL => self::prunable($db)]),
            vec['model:prune', '--except='.self::MODEL],
        );
        self::assertStringContainsString('No prunable models found.', $output);
        self::assertSame(5, await self::rows($db));
    }
}

<<__EntryPoint>>
async function prune_command_test(): Awaitable<void> {
    await (new PruneCommandTest())->run();
}
