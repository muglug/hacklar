namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use function Hacklar\Test\Laravel\Integration\Database\integration_database;

/**
 * Port of laravel/framework tests/Database/DatabaseSoftDeletingScopeTest.php.
 *
 * SoftDeletingScopeModelStub becomes the soft-deleting fixture DbtUpdate4
 * over an in-memory SQLite database, whose generated query registers the
 * SoftDeletingScope and its extensions.
 *
 * Hack-forced differences:
 * - Model queries select the schema's columns by name, so the SQL is
 *   checked from the FROM clause on. The deleted_at condition is
 *   qualified with the table once the query joins another table; on a
 *   lone table it is the bare column, grouped as a scope.
 * - testApplyingScopeToABuilder applies the model's own scope by reading
 *   the scoped query, as the scope's constructor takes the typed column.
 */
final class DatabaseSoftDeletingScopeTest extends TestCase {
    public async function testApplyingScopeToABuilder(): Awaitable<void> {
        $db = await integration_database();
        self::assertStringEndsWith(
            ' FROM `dbt_update4` WHERE (`deleted_at` IS NULL)',
            Models\DbtUpdate4::query($db)->toSql()->text(),
        );
    }

    public async function testRestoreExtension(): Awaitable<void> {
        $db = await integration_database();
        await Models\DbtUpdate4::query($db)->forceCreate(
            shape('id' => 1, 'deleted_at' => '2023-01-01 00:00:00'),
        );
        await Models\DbtUpdate4::query($db)->forceCreate(shape('id' => 2));

        await Models\DbtUpdate4::query($db)->withTrashed()->restore();

        self::assertSame(
            0,
            await Models\DbtUpdate4::query($db)
                ->withoutGlobalScopes()
                ->whereNotNull(#deleted_at)
                ->count(),
        );
    }

    public async function testWithTrashedExtension(): Awaitable<void> {
        $db = await integration_database();
        self::assertStringEndsWith(
            ' FROM `dbt_update4` WHERE (`deleted_at` IS NULL)',
            Models\DbtUpdate4::query($db)->toSql()->text(),
        );
        // The removed scope leaves an empty group, compiled as 1 = 1.
        self::assertStringEndsWith(
            ' FROM `dbt_update4` WHERE 1 = 1',
            Models\DbtUpdate4::query($db)->withTrashed()->toSql()->text(),
        );
    }

    public async function testOnlyTrashedExtension(): Awaitable<void> {
        $db = await integration_database();
        self::assertStringEndsWith(
            ' FROM `dbt_update4` WHERE `deleted_at` IS NOT NULL',
            Models\DbtUpdate4::query($db)->onlyTrashed()->toSql()->text(),
        );
    }

    public async function testWithoutTrashedExtension(): Awaitable<void> {
        $db = await integration_database();
        self::assertStringEndsWith(
            ' FROM `dbt_update4` WHERE `deleted_at` IS NULL',
            Models\DbtUpdate4::query($db)->withoutTrashed()->toSql()->text(),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_soft_deleting_scope_test(): Awaitable<void> {
    await (new DatabaseSoftDeletingScopeTest())->run();
}
