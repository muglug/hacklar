namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework
 * tests/Database/DatabaseMigrationRollbackCommandTest.php, together with
 * DatabaseMigrationResetCommandTest.php.
 *
 * The commands run the real migrator on an in-memory database, migrated
 * first, instead of checking a Migrator double's arguments, so the tests
 * check the tables left. --database is not offered (a migrator is built on
 * one connection). ResetCommandTest's testRefreshCommandExitsWhenProhibited
 * checks that the tables are left, where Laravel checks that the migrator
 * was not asked for its paths.
 */
final class DatabaseMigrationRollbackCommandTest extends TestCase {
    private static async function migrated(
        vec<string> $options = vec['migrate'],
    ): Awaitable<(\Illuminate\Console\Application, Connection)> {
        $db = await SQLiteConnector::open(':memory:');
        $artisan = migration_artisan(
            $db,
            \HH\Lib\Vec\concat(migrations_one(), migrations_two()),
        );
        await run_artisan($artisan, $options);
        return tuple($artisan, $db);
    }

    private static function hasTable(
        Connection $db,
        string $table,
    ): Awaitable<bool> {
        return $db->getSchemaBuilder()->hasTable($table);
    }

    public async function testRollbackCommandCallsMigratorWithProperArguments(
    ): Awaitable<void> {
        list($artisan, $db) = await self::migrated();
        list($code, $output) =
            await run_artisan($artisan, vec['migrate:rollback']);
        self::assertSame(0, $code);
        self::assertStringContainsString('Rolling back migrations.', $output);
        self::assertFalse(await self::hasTable($db, 'users'));
        self::assertFalse(await self::hasTable($db, 'flights'));
    }

    public async function testRollbackCommandCallsMigratorWithStepOption(
    ): Awaitable<void> {
        list($artisan, $db) = await self::migrated();
        await run_artisan($artisan, vec['migrate:rollback', '--step=2']);
        self::assertTrue(await self::hasTable($db, 'users'));
        self::assertFalse(await self::hasTable($db, 'password_resets'));
        self::assertFalse(await self::hasTable($db, 'flights'));
    }

    public async function testRollbackCommandCanBePretended(): Awaitable<void> {
        list($artisan, $db) = await self::migrated();
        list($_, $output) =
            await run_artisan($artisan, vec['migrate:rollback', '--pretend']);
        self::assertStringContainsString('drop table', $output);
        self::assertTrue(await self::hasTable($db, 'users'));
        self::assertTrue(await self::hasTable($db, 'flights'));
    }

    public async function testRollbackCommandCanBePretendedWithStepOption(
    ): Awaitable<void> {
        list($artisan, $db) = await self::migrated();
        list($_, $output) = await run_artisan(
            $artisan,
            vec['migrate:rollback', '--pretend', '--step=1'],
        );
        self::assertStringContainsString('flights', $output);
        self::assertStringNotContainsString('password_resets', $output);
        self::assertTrue(await self::hasTable($db, 'flights'));
    }

    // Added: --batch rolls back the given batch only.
    public async function testRollbackCommandCallsMigratorWithBatchOption(
    ): Awaitable<void> {
        list($artisan, $db) = await self::migrated(vec['migrate', '--step']);
        await run_artisan($artisan, vec['migrate:rollback', '--batch=2']);
        self::assertTrue(await self::hasTable($db, 'users'));
        self::assertFalse(await self::hasTable($db, 'password_resets'));
        self::assertTrue(await self::hasTable($db, 'flights'));
    }

    // ResetCommandTest::testResetCommandCallsMigratorWithProperArguments.
    public async function testResetCommandCallsMigratorWithProperArguments(
    ): Awaitable<void> {
        list($artisan, $db) = await self::migrated(vec['migrate', '--step']);
        list($code, $_) = await run_artisan($artisan, vec['migrate:reset']);
        self::assertSame(0, $code);
        self::assertFalse(await self::hasTable($db, 'users'));
        self::assertFalse(await self::hasTable($db, 'password_resets'));
        self::assertFalse(await self::hasTable($db, 'flights'));
    }

    // ResetCommandTest::testResetCommandCanBePretended.
    public async function testResetCommandCanBePretended(): Awaitable<void> {
        list($artisan, $db) = await self::migrated(vec['migrate', '--step']);
        list($_, $output) =
            await run_artisan($artisan, vec['migrate:reset', '--pretend']);
        self::assertStringContainsString('drop table', $output);
        self::assertTrue(await self::hasTable($db, 'users'));
    }

    // ResetCommandTest::testRefreshCommandExitsWhenProhibited.
    public async function testResetCommandExitsWhenProhibited(
    ): Awaitable<void> {
        list($artisan, $db) = await self::migrated();
        \Illuminate\Database\Console\Migrations\ResetCommand::prohibit();
        try {
            list($code, $_) = await run_artisan($artisan, vec['migrate:reset']);
        } finally {
            \Illuminate\Database\Console\Migrations\ResetCommand::prohibit(
                false,
            );
        }
        self::assertSame(1, $code);
        self::assertTrue(await self::hasTable($db, 'users'));
    }
}

<<__EntryPoint>>
async function database_migration_rollback_command_test(): Awaitable<void> {
    await (new DatabaseMigrationRollbackCommandTest())->run();
}
