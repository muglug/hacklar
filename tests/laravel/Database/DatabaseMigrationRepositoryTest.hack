namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Migrations\DatabaseMigrationRepository;

/**
 * Port of laravel/framework tests/Database/DatabaseMigrationRepositoryTest.php.
 *
 * The repository writes raw SQL to its connection rather than through a
 * query builder, so the tests run against a real in-memory database
 * instead of Connection and query builder doubles, and check what the
 * ledger holds. The ledger's key column is id (the migration name), which
 * records return as 'migration'.
 */
final class DatabaseMigrationRepositoryTest extends TestCase {
    private static async function repository(
    ): Awaitable<DatabaseMigrationRepository> {
        $db = await SQLiteConnector::connect(':memory:');
        $repository = new DatabaseMigrationRepository($db, 'migrations');
        await $repository->createRepository();
        return $repository;
    }

    public async function testGetRanMigrationsListMigrationsByPackage(
    ): Awaitable<void> {
        $repo = await self::repository();
        await $repo->log('foo', 2);
        await $repo->log('bar', 1);
        await $repo->log('baz', 1);
        self::assertEquals(vec['bar', 'baz', 'foo'], await $repo->getRan());
    }

    public async function testGetLastMigrationsGetsAllMigrationsWithTheLatestBatchNumber(
    ): Awaitable<void> {
        $repo = await self::repository();
        await $repo->log('bar', 1);
        await $repo->log('foo', 2);
        await $repo->log('qux', 2);
        self::assertEquals(
            vec[
                shape('migration' => 'qux', 'batch' => 2),
                shape('migration' => 'foo', 'batch' => 2),
            ],
            await $repo->getLast(),
        );
    }

    public async function testLogMethodInsertsRecordIntoMigrationTable(
    ): Awaitable<void> {
        $repo = await self::repository();
        await $repo->log('bar', 1);
        self::assertEquals(
            dict['bar' => 1],
            await $repo->getMigrationBatches(),
        );
    }

    public async function testDeleteMethodRemovesAMigrationFromTheTable(
    ): Awaitable<void> {
        $repo = await self::repository();
        await $repo->log('foo', 1);
        await $repo->log('bar', 1);
        await $repo->delete(shape('migration' => 'foo', 'batch' => 1));
        self::assertEquals(vec['bar'], await $repo->getRan());
    }

    public async function testGetNextBatchNumberReturnsLastBatchNumberPlusOne(
    ): Awaitable<void> {
        $repo = await self::repository();
        self::assertSame(1, await $repo->getNextBatchNumber());
        await $repo->log('foo', 1);
        self::assertSame(2, await $repo->getNextBatchNumber());
    }

    public async function testGetLastBatchNumberReturnsMaxBatch(
    ): Awaitable<void> {
        $repo = await self::repository();
        await $repo->log('foo', 1);
        await $repo->log('bar', 3);
        await $repo->log('baz', 2);
        self::assertSame(3, await $repo->getLastBatchNumber());
    }

    public async function testCreateRepositoryCreatesProperDatabaseTable(
    ): Awaitable<void> {
        $db = await SQLiteConnector::connect(':memory:');
        $repo = new DatabaseMigrationRepository($db, 'migrations');
        self::assertFalse(await $repo->repositoryExists());
        await $repo->createRepository();
        self::assertTrue(await $repo->repositoryExists());
        self::assertTrue(
            await $db->getSchemaBuilder()
                ->hasColumns('migrations', vec['id', 'batch']),
        );
        // Creating it again leaves it as it is.
        await $repo->log('foo', 1);
        await $repo->createRepository();
        self::assertEquals(vec['foo'], await $repo->getRan());
    }

    // Added: a ledger from before batches gains the column, and its rows
    // count as batch 1.
    public async function testCreateRepositoryAddsTheBatchColumn(
    ): Awaitable<void> {
        $db = await SQLiteConnector::connect(':memory:');
        await $db->statement(\Hacklar\Sql::raw(
            'CREATE TABLE migrations (id VARCHAR(190) PRIMARY KEY)',
        ));
        await $db->statement(
            \Hacklar\Sql::raw("INSERT INTO migrations (id) VALUES ('old')"),
        );
        $repo = new DatabaseMigrationRepository($db, 'migrations');
        await $repo->createRepository();
        self::assertEquals(
            dict['old' => 1],
            await $repo->getMigrationBatches(),
        );
        self::assertSame(2, await $repo->getNextBatchNumber());
    }

    // Added: getMigrations() returns the last N migrations, newest first.
    public async function testGetMigrationsReturnsTheLastSteps(
    ): Awaitable<void> {
        $repo = await self::repository();
        await $repo->log('a', 1);
        await $repo->log('b', 2);
        await $repo->log('c', 3);
        self::assertEquals(
            vec[
                shape('migration' => 'c', 'batch' => 3),
                shape('migration' => 'b', 'batch' => 2),
            ],
            await $repo->getMigrations(2),
        );
    }
}

<<__EntryPoint>>
async function database_migration_repository_test(): Awaitable<void> {
    await (new DatabaseMigrationRepositoryTest())->run();
}
