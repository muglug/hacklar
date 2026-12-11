namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Migrations\DatabaseMigrationRepository;

/**
 * Port of laravel/framework
 * tests/Database/DatabaseMigrationRefreshCommandTest.php.
 *
 * migrate:refresh calls the registered migrate:reset or migrate:rollback
 * and migrate commands, so the tests run it on a real in-memory database
 * and check the ledger it leaves, instead of checking the commands a
 * double application receives. testRefreshCommandExitsWhenProhibited
 * checks that the ledger is untouched, where Laravel checks that no
 * command was called.
 */
final class DatabaseMigrationRefreshCommandTest extends TestCase {
    public async function testRefreshCommandCallsCommandsWithProperArguments(
    ): Awaitable<void> {
        $db = await SQLiteConnector::open(':memory:');
        $artisan = migration_artisan($db, migrations_one());
        await run_artisan($artisan, vec['migrate', '--step']);
        list($code, $output) =
            await run_artisan($artisan, vec['migrate:refresh']);
        self::assertSame(0, $code);
        self::assertStringContainsString('Rolling back migrations.', $output);
        self::assertStringContainsString('Running migrations.', $output);
        // Reset and migrate again: everything is in one new batch.
        self::assertSame(
            dict[
                '2016_01_01_000000_create_users_table' => 1,
                '2016_01_01_100000_create_password_resets_table' => 1,
            ],
            await (new DatabaseMigrationRepository($db))->getMigrationBatches(),
        );
    }

    public async function testRefreshCommandCallsCommandsWithStep(
    ): Awaitable<void> {
        $db = await SQLiteConnector::open(':memory:');
        $artisan = migration_artisan($db, migrations_one());
        await run_artisan($artisan, vec['migrate', '--step']);
        await run_artisan($artisan, vec['migrate:refresh', '--step=1']);
        // Only the last migration was rolled back and migrated again.
        self::assertSame(
            dict[
                '2016_01_01_000000_create_users_table' => 1,
                '2016_01_01_100000_create_password_resets_table' => 2,
            ],
            await (new DatabaseMigrationRepository($db))->getMigrationBatches(),
        );
        self::assertTrue(
            await $db->getSchemaBuilder()->hasTable('password_resets'),
        );
    }

    public async function testRefreshCommandExitsWhenProhibited(
    ): Awaitable<void> {
        $db = await SQLiteConnector::open(':memory:');
        $artisan = migration_artisan($db, migrations_one());
        await run_artisan($artisan, vec['migrate', '--step']);
        \Illuminate\Database\Console\Migrations\RefreshCommand::prohibit();
        try {
            list($code, $_) =
                await run_artisan($artisan, vec['migrate:refresh']);
        } finally {
            \Illuminate\Database\Console\Migrations\RefreshCommand::prohibit(
                false,
            );
        }
        self::assertSame(1, $code);
        self::assertSame(
            dict[
                '2016_01_01_000000_create_users_table' => 1,
                '2016_01_01_100000_create_password_resets_table' => 2,
            ],
            await (new DatabaseMigrationRepository($db))->getMigrationBatches(),
        );
    }
}

<<__EntryPoint>>
async function database_migration_refresh_command_test(): Awaitable<void> {
    await (new DatabaseMigrationRefreshCommandTest())->run();
}
