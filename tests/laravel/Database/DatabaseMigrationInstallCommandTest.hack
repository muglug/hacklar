namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework
 * tests/Database/DatabaseMigrationInstallCommandTest.php.
 *
 * The command runs on a real in-memory database rather than a repository
 * double. --database sets the repository's source, which names the ledger's
 * connection only for Laravel's resolver; here a repository is built on
 * one connection.
 */
final class DatabaseMigrationInstallCommandTest extends TestCase {
    public async function testFireCallsRepositoryToInstall(): Awaitable<void> {
        $db = await SQLiteConnector::connect(':memory:');
        list($code, $output) = await run_artisan(
            migration_artisan($db, vec[]),
            vec['migrate:install', '--database=foo'],
        );
        self::assertSame(0, $code);
        self::assertStringContainsString(
            'Migration table created successfully.',
            $output,
        );
        self::assertTrue(
            await $db->getSchemaBuilder()->hasTable('lara_migrations'),
        );
    }

    public async function testFireCallsRepositoryToInstallExists(
    ): Awaitable<void> {
        $db = await SQLiteConnector::connect(':memory:');
        $artisan = migration_artisan($db, vec[]);
        await run_artisan($artisan, vec['migrate:install']);
        list($code, $output) =
            await run_artisan($artisan, vec['migrate:install']);
        self::assertSame(0, $code);
        self::assertStringContainsString(
            'Migration table created successfully.',
            $output,
        );
    }
}

<<__EntryPoint>>
async function database_migration_install_command_test(): Awaitable<void> {
    await (new DatabaseMigrationInstallCommandTest())->run();
}
