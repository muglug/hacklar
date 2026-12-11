namespace Hacklar\Test\Laravel\Integration\Database;

use namespace Hacklar\Test\Laravel\Database as Fixtures;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Migrations\DatabaseMigrationRepository;

/**
 * Port of laravel/framework
 * tests/Integration/Database/MigrateWithRealpathTest.php.
 *
 * Migrations are a registered manifest rather than files under a real
 * path, so --path and --realpath are not offered: setUp's migrate runs
 * the Integration/Database/Fixtures manifest on an in-memory database.
 * The ledger keeps this project's columns (the migration ID is its key),
 * so the migrated row is read through the repository's batches.
 */
final class MigrateWithRealpathTest extends TestCase {
    private static async function migrated(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        $artisan =
            Fixtures\migration_artisan($db, Fixtures\members_migrations());
        await Fixtures\run_artisan($artisan, vec['migrate']);
        return $db;
    }

    public async function testRealpathMigrationHasProperlyExecuted(
    ): Awaitable<void> {
        $db = await self::migrated();
        self::assertTrue(await $db->getSchemaBuilder()->hasTable('members'));
    }

    public async function testMigrationsHasTheMigratedTable(): Awaitable<void> {
        $db = await self::migrated();
        self::assertSame(
            dict['2014_10_12_000000_create_members_table' => 1],
            await (new DatabaseMigrationRepository($db))->getMigrationBatches(),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_database_migrate_with_realpath_test(
): Awaitable<void> {
    await (new MigrateWithRealpathTest())->run();
}
