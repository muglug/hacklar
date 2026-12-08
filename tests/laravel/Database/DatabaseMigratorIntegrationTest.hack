namespace Hacklar\Test\Laravel\Database;

use namespace HH\Lib\Vec;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Migrations\{DatabaseMigrationRepository, Migrator};

/**
 * Port of laravel/framework tests/Database/DatabaseMigratorIntegrationTest.php.
 *
 * The migrator takes manifest records (see MigrationFixtures.hack) where
 * Laravel takes migration paths, so "multiple paths" are concatenated
 * manifests, and reset() takes the same list either way. Each test builds
 * its own in-memory database, as Laravel's setUp() does, and the migrator
 * writes to a scripted output instead of a double.
 *
 * With DB_CONNECTION=mysql the tests run on the MySQL test database
 * (make test-mysql), where runs hold the advisory migration lock.
 *
 * testMigrationsDefaultConnectionCanBeChanged resolves the second
 * connection through Migrator::resolveConnectionsUsing(), and runs on
 * SQLite alone. testMigrationsCanBeProperlySortedAcrossMultiplePaths sorts
 * manifest records by ID with getMigrationFiles(), where upstream sorts
 * files.
 *
 * Left out:
 * - testMigrationsCanEachDefineConnection,
 *   testMigratorCannotChangeDefinedMigrationConnection and the
 *   testConnectionPriorToMigrationIsNotChanged* cases: manifest records
 *   name no connection of their own, and the migrator does not change the
 *   resolver's default connection.
 */
final class DatabaseMigratorIntegrationTest extends TestCase {
    private static \Hacklar\Dialect $dialect = \Hacklar\Dialect::SQLITE;
    private static string $prefix = '';

    // An in-memory database, or with DB_CONNECTION=mysql the shared test
    // database, where the fixtures' tables take a prefix and are dropped
    // first.
    private static async function migrator(
    ): Awaitable<(Migrator, Connection)> {
        if (\App\setting('DB_CONNECTION', 'sqlite') === 'mysql') {
            $db = await \App\connect();
            self::$prefix = 'migrator_test_';
            foreach (
                vec['flights', 'password_resets', 'users', 'migrations'] as
                    $table
            )
                await $db->getSchemaBuilder()
                    ->dropIfExists(self::$prefix.$table);
        } else {
            $db = await SQLiteConnector::open(':memory:');
            self::$prefix = '';
        }
        self::$dialect = $db->dialect();
        $repository =
            new DatabaseMigrationRepository($db, self::$prefix.'migrations');
        if (!await $repository->repositoryExists())
            await $repository->createRepository();
        $migrator = new Migrator($repository, $db);
        $migrator->setOutput(scripted_output()[0]);
        return tuple($migrator, $db);
    }

    private static function hasTable(
        Connection $db,
        string $table,
    ): Awaitable<bool> {
        return $db->getSchemaBuilder()->hasTable(self::$prefix.$table);
    }

    public async function testBasicMigrationOfSingleFolder(): Awaitable<void> {
        list($migrator, $db) = await self::migrator();
        $ran = await $migrator->runPending(
            migrations_one(self::$dialect, self::$prefix),
        );

        self::assertTrue(await self::hasTable($db, 'users'));
        self::assertTrue(await self::hasTable($db, 'password_resets'));

        self::assertStringContainsString('users', $ran[0]);
        self::assertStringContainsString('password_resets', $ran[1]);
    }

    public async function testMigrationsDefaultConnectionCanBeChanged(
    ): Awaitable<void> {
        list($migrator, $db) = await self::migrator();
        if (self::$dialect !== \Hacklar\Dialect::SQLITE) return;
        $second = await SQLiteConnector::open(':memory:');
        Migrator::resolveConnectionsUsing(
            $name ==> $name === 'sqlite2' ? $second : $db,
        );
        try {
            $ran = await $migrator->usingConnection(
                'sqlite2',
                () ==> $migrator->runPending(
                    migrations_one(self::$dialect, self::$prefix),
                ),
            );
        } finally {
            Migrator::resolveConnectionsUsing(null);
        }

        self::assertFalse(await self::hasTable($db, 'users'));
        self::assertFalse(await self::hasTable($db, 'password_resets'));
        self::assertTrue(await self::hasTable($second, 'users'));
        self::assertTrue(await self::hasTable($second, 'password_resets'));
        self::assertStringContainsString('users', $ran[0]);
        self::assertStringContainsString('password_resets', $ran[1]);
        self::assertSame($db, $migrator->resolveConnection());
    }

    public async function testMigrationsCanBeProperlySortedAcrossMultiplePaths(
    ): Awaitable<void> {
        list($migrator, $_) = await self::migrator();
        $migrator->path(migrations_two(self::$dialect, self::$prefix));
        self::assertSame(
            vec[
                '2014_10_12_000000_create_members_table',
                '2014_10_13_000000_skipped_migration',
                '2016_01_01_000000_create_users_table',
                '2016_01_01_100000_create_password_resets_table',
                '2016_01_01_200000_create_flights_table',
            ],
            Vec\keys(
                $migrator->getMigrationFiles(Vec\concat(
                    migrations_one(self::$dialect, self::$prefix),
                    members_migrations(),
                )),
            ),
        );
    }

    public async function testMigrationsCanBeRolledBack(): Awaitable<void> {
        list($migrator, $db) = await self::migrator();
        await $migrator->runPending(
            migrations_one(self::$dialect, self::$prefix),
        );
        self::assertTrue(await self::hasTable($db, 'users'));
        self::assertTrue(await self::hasTable($db, 'password_resets'));
        $rolledBack = await $migrator->rollback(
            migrations_one(self::$dialect, self::$prefix),
        );
        self::assertFalse(await self::hasTable($db, 'users'));
        self::assertFalse(await self::hasTable($db, 'password_resets'));

        self::assertStringContainsString('password_resets', $rolledBack[0]);
        self::assertStringContainsString('users', $rolledBack[1]);
    }

    public async function testMigrationsCanBeResetUsingAnArray(
    ): Awaitable<void> {
        list($migrator, $db) = await self::migrator();
        await $migrator->runPending(
            migrations_one(self::$dialect, self::$prefix),
        );
        self::assertTrue(await self::hasTable($db, 'users'));
        self::assertTrue(await self::hasTable($db, 'password_resets'));
        $rolledBack = await $migrator->reset(
            migrations_one(self::$dialect, self::$prefix),
        );
        self::assertFalse(await self::hasTable($db, 'users'));
        self::assertFalse(await self::hasTable($db, 'password_resets'));

        self::assertStringContainsString('password_resets', $rolledBack[0]);
        self::assertStringContainsString('users', $rolledBack[1]);
    }

    public async function testNoErrorIsThrownWhenNoOutstandingMigrationsExist(
    ): Awaitable<void> {
        list($migrator, $db) = await self::migrator();
        await $migrator->runPending(
            migrations_one(self::$dialect, self::$prefix),
        );
        self::assertTrue(await self::hasTable($db, 'users'));
        self::assertTrue(await self::hasTable($db, 'password_resets'));
        self::assertSame(
            vec[],
            await $migrator->runPending(
                migrations_one(self::$dialect, self::$prefix),
            ),
        );
    }

    public async function testNoErrorIsThrownWhenNothingToRollback(
    ): Awaitable<void> {
        list($migrator, $db) = await self::migrator();
        await $migrator->runPending(
            migrations_one(self::$dialect, self::$prefix),
        );
        self::assertTrue(await self::hasTable($db, 'users'));
        self::assertTrue(await self::hasTable($db, 'password_resets'));
        await $migrator->rollback(
            migrations_one(self::$dialect, self::$prefix),
        );
        self::assertFalse(await self::hasTable($db, 'users'));
        self::assertFalse(await self::hasTable($db, 'password_resets'));
        self::assertSame(
            vec[],
            await $migrator->rollback(
                migrations_one(self::$dialect, self::$prefix),
            ),
        );
    }

    public async function testMigrationsCanRunAcrossMultiplePaths(
    ): Awaitable<void> {
        list($migrator, $db) = await self::migrator();
        await $migrator->runPending(
            Vec\concat(
                migrations_one(self::$dialect, self::$prefix),
                migrations_two(self::$dialect, self::$prefix),
            ),
        );
        self::assertTrue(await self::hasTable($db, 'users'));
        self::assertTrue(await self::hasTable($db, 'password_resets'));
        self::assertTrue(await self::hasTable($db, 'flights'));
    }

    public async function testMigrationsCanBeRolledBackAcrossMultiplePaths(
    ): Awaitable<void> {
        list($migrator, $db) = await self::migrator();
        $all = Vec\concat(
            migrations_one(self::$dialect, self::$prefix),
            migrations_two(self::$dialect, self::$prefix),
        );
        await $migrator->runPending($all);
        self::assertTrue(await self::hasTable($db, 'flights'));
        await $migrator->rollback($all);
        self::assertFalse(await self::hasTable($db, 'users'));
        self::assertFalse(await self::hasTable($db, 'password_resets'));
        self::assertFalse(await self::hasTable($db, 'flights'));
    }

    public async function testMigrationsCanBeResetAcrossMultiplePaths(
    ): Awaitable<void> {
        list($migrator, $db) = await self::migrator();
        $all = Vec\concat(
            migrations_one(self::$dialect, self::$prefix),
            migrations_two(self::$dialect, self::$prefix),
        );
        await $migrator->runPending(
            migrations_one(self::$dialect, self::$prefix),
        );
        await $migrator->runPending($all);
        self::assertTrue(await self::hasTable($db, 'flights'));
        self::assertSame(
            vec[
                '2016_01_01_200000_create_flights_table',
                '2016_01_01_100000_create_password_resets_table',
                '2016_01_01_000000_create_users_table',
            ],
            await $migrator->reset($all),
        );
        self::assertFalse(await self::hasTable($db, 'users'));
        self::assertFalse(await self::hasTable($db, 'password_resets'));
        self::assertFalse(await self::hasTable($db, 'flights'));
    }

    // Added: a step run gives each migration its own batch, so a rollback
    // undoes only the last one.
    public async function testStepRunsGiveEachMigrationABatch(
    ): Awaitable<void> {
        list($migrator, $db) = await self::migrator();
        await $migrator->runPending(
            migrations_one(self::$dialect, self::$prefix),
            shape('step' => 1),
        );
        self::assertSame(
            dict[
                '2016_01_01_000000_create_users_table' => 1,
                '2016_01_01_100000_create_password_resets_table' => 2,
            ],
            await $migrator->getRepository()->getMigrationBatches(),
        );
        await $migrator->rollback(
            migrations_one(self::$dialect, self::$prefix),
        );
        self::assertTrue(await self::hasTable($db, 'users'));
        self::assertFalse(await self::hasTable($db, 'password_resets'));
    }

    // Added: a pretended run reports its statements and changes nothing.
    public async function testPretendRunsNothing(): Awaitable<void> {
        list($migrator, $db) = await self::migrator();
        $output = new \HH\Lib\IO\MemoryHandle();
        $migrator->setOutput(\Illuminate\Console\OutputStyle::scripted(
            new \HH\Lib\IO\MemoryHandle(),
            $output,
            new \HH\Lib\IO\MemoryHandle(),
            false,
        ));
        await $migrator->runPending(
            migrations_one(self::$dialect, self::$prefix),
            shape('pretend' => true),
        );
        self::assertFalse(await self::hasTable($db, 'users'));
        self::assertStringContainsString('create table', $output->getBuffer());
        self::assertStringContainsString(
            'users_email_unique',
            $output->getBuffer(),
        );
    }

    // From tests/Integration/Migration/MigratorTest.php: shouldSkip()
    // reports a migration whose shouldRun() declines it.
    public async function testShouldSkip(): Awaitable<void> {
        list($migrator, $_db) = await self::migrator();
        self::assertFalse(
            $migrator->shouldSkip(
                shape('id' => 'create_people', 'statements' => vec[]),
            ),
        );
        self::assertFalse(
            $migrator->shouldSkip(shape(
                'id' => 'create_people',
                'statements' => vec[],
                'should_run' => () ==> true,
            )),
        );
        self::assertTrue(
            $migrator->shouldSkip(shape(
                'id' => 'add_age_to_people',
                'statements' => vec[],
                'should_run' => () ==> false,
            )),
        );
    }

    // Added: the name is the file name without its extension.
    public async function testGetMigrationName(): Awaitable<void> {
        list($migrator, $_db) = await self::migrator();
        self::assertSame(
            '2014_10_12_000000_create_people_table',
            $migrator->getMigrationName(
                'database/migrations/2014_10_12_000000_create_people_table.hack',
            ),
        );
    }
}

<<__EntryPoint>>
async function database_migrator_integration_test(): Awaitable<void> {
    await (new DatabaseMigratorIntegrationTest())->run();
}
