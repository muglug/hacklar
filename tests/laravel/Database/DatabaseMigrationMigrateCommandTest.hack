namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Migrations\DatabaseMigrationRepository;

/**
 * Port of laravel/framework
 * tests/Database/DatabaseMigrationMigrateCommandTest.php.
 *
 * The command runs the real migrator over manifest records on an in-memory
 * database, instead of checking the arguments a Migrator double receives,
 * so each test checks the tables and ledger the run leaves.
 *
 * Left out:
 * - testTheDatabaseMayBeSet: migrate has no --database; a migrator is built
 *   on one connection.
 */
final class DatabaseMigrationMigrateCommandTest extends TestCase {
    private static function batches(
        Connection $db,
    ): Awaitable<dict<string, int>> {
        return (new DatabaseMigrationRepository($db))->getMigrationBatches();
    }

    public async function testBasicMigrationsCallMigratorWithProperArguments(
    ): Awaitable<void> {
        $db = await SQLiteConnector::connect(':memory:');
        list($code, $output) = await run_artisan(
            migration_artisan($db, migrations_one()),
            vec['migrate'],
        );
        self::assertSame(0, $code);
        self::assertStringContainsString('Running migrations.', $output);
        self::assertSame(
            dict[
                '2016_01_01_000000_create_users_table' => 1,
                '2016_01_01_100000_create_password_resets_table' => 1,
            ],
            await self::batches($db),
        );
    }

    public async function testMigrationsCanBeRunWithStoredSchema(
    ): Awaitable<void> {
        $path = \sys_get_temp_dir().
            '/hacklar-migrate-schema-'.
            \bin2hex(\random_bytes(6)).
            '.sql';
        try {
            $dumped = await SQLiteConnector::connect(':memory:');
            await run_artisan(
                migration_artisan($dumped, vec[migrations_one()[0]]),
                vec['migrate'],
            );
            await $dumped->getSchemaState()
                ->withMigrationTable('lara_migrations')
                ->dump($dumped, $path);

            $db = await SQLiteConnector::connect(':memory:');
            list($code, $output) = await run_artisan(
                migration_artisan($db, migrations_one(), $path),
                vec['migrate'],
            );
            self::assertSame(0, $code);
            self::assertStringContainsString(
                'Loading stored database schemas.',
                $output,
            );
            self::assertTrue(await $db->getSchemaBuilder()->hasTable('users'));
            self::assertSame(
                dict[
                    '2016_01_01_000000_create_users_table' => 1,
                    '2016_01_01_100000_create_password_resets_table' => 2,
                ],
                await self::batches($db),
            );
        } finally {
            if (\is_file($path)) \unlink($path);
        }
    }

    public async function testMigrationRepositoryCreatedWhenNecessary(
    ): Awaitable<void> {
        $db = await SQLiteConnector::connect(':memory:');
        list($_, $output) = await run_artisan(
            migration_artisan($db, migrations_one()),
            vec['migrate'],
        );
        self::assertStringContainsString('Creating migration table', $output);
        self::assertTrue(
            await $db->getSchemaBuilder()->hasTable('lara_migrations'),
        );
    }

    public async function testTheCommandMayBePretended(): Awaitable<void> {
        $db = await SQLiteConnector::connect(':memory:');
        list($code, $_) = await run_artisan(
            migration_artisan($db, migrations_one()),
            vec['migrate', '--pretend'],
        );
        self::assertSame(0, $code);
        self::assertFalse(await $db->getSchemaBuilder()->hasTable('users'));
        self::assertSame(dict[], await self::batches($db));
    }

    public async function testStepMayBeSet(): Awaitable<void> {
        $db = await SQLiteConnector::connect(':memory:');
        await run_artisan(
            migration_artisan($db, migrations_one()),
            vec['migrate', '--step'],
        );
        self::assertSame(
            dict[
                '2016_01_01_000000_create_users_table' => 1,
                '2016_01_01_100000_create_password_resets_table' => 2,
            ],
            await self::batches($db),
        );
    }

    public async function testSchemaOnlySkipsMigrations(): Awaitable<void> {
        $db = await SQLiteConnector::connect(':memory:');
        list($code, $_) = await run_artisan(
            migration_artisan($db, migrations_one()),
            vec['migrate', '--schema-only'],
        );
        self::assertSame(0, $code);
        self::assertFalse(await $db->getSchemaBuilder()->hasTable('users'));
    }

    // Added: migrate:status lists the ledger's batches, and fails before
    // the ledger exists, as Laravel's does.
    public async function testStatusListsBatches(): Awaitable<void> {
        $db = await SQLiteConnector::connect(':memory:');
        $artisan = migration_artisan($db, migrations_one());
        list($code, $output) =
            await run_artisan($artisan, vec['migrate:status']);
        self::assertSame(1, $code);
        self::assertStringContainsString('Migration table not found.', $output);
        await run_artisan($artisan, vec['migrate', '--step']);
        list($code, $output) =
            await run_artisan($artisan, vec['migrate:status']);
        self::assertSame(0, $code);
        self::assertStringContainsString('[2] Ran', $output);
    }
}

<<__EntryPoint>>
async function database_migration_migrate_command_test(): Awaitable<void> {
    await (new DatabaseMigrationMigrateCommandTest())->run();
}
