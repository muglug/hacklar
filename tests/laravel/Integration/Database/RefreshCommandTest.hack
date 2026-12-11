namespace Hacklar\Test\Laravel\Integration\Database;

use namespace Hacklar\Test\Laravel\Database as Fixtures;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Integration/Database/RefreshCommandTest.php.
 *
 * Migrations are a registered manifest rather than files under a path, so
 * --path and --realpath are not offered: both cases run migrate:refresh
 * over the Integration/Database/Fixtures manifest (members, and a
 * migration whose shouldRun() declines it) on an in-memory database.
 */
final class RefreshCommandTest extends TestCase {
    public async function testRefreshWithoutRealpath(): Awaitable<void> {
        await self::migrateRefresh();
    }

    public async function testRefreshWithRealpath(): Awaitable<void> {
        await self::migrateRefresh();
    }

    private static async function migrateRefresh(): Awaitable<void> {
        $db = await SQLiteConnector::open(':memory:');
        $artisan =
            Fixtures\migration_artisan($db, Fixtures\members_migrations());
        list($code, $_) =
            await Fixtures\run_artisan($artisan, vec['migrate:refresh']);
        self::assertSame(0, $code);
        await $db->statement(Sql::raw(
            "insert into members (name, email, password) values ('foo', 'foo@bar', 'secret')",
        ));
        self::assertEquals(
            1,
            await $db->scalar(Sql::raw('select count(*) from members')),
        );
        await Fixtures\run_artisan($artisan, vec['migrate:refresh']);
        self::assertEquals(
            0,
            await $db->scalar(Sql::raw('select count(*) from members')),
        );
        self::assertFalse(await $db->getSchemaBuilder()->hasTable('skipped'));
    }
}

<<__EntryPoint>>
async function laravel_integration_database_refresh_command_test(
): Awaitable<void> {
    await (new RefreshCommandTest())->run();
}
