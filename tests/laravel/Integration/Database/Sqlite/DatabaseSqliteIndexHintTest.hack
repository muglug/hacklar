namespace Hacklar\Test\Laravel\Integration\Database\Sqlite;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Schema\Blueprint;

/**
 * Port of laravel/framework tests/Integration/Database/Sqlite/DatabaseSqliteIndexHintTest.php.
 *
 * The posts table becomes the fixture DbtHintPost, created through the
 * schema builder of an in-memory SQLite database, so its index names carry
 * the fixture's table name. The data provider becomes one test per row.
 */
final class DatabaseSqliteIndexHintTest extends TestCase {
    public async function testForceIndexNamedIndex(): Awaitable<void> {
        await self::assertForceIndex('dbt_hint_posts_user_id_index');
    }

    public async function testForceIndexPrimaryKey(): Awaitable<void> {
        await self::assertForceIndex('PRIMARY');
    }

    public async function testForceIndexMultipleIndexes(): Awaitable<void> {
        await self::assertForceIndex(
            'dbt_hint_posts_user_id_index, dbt_hint_posts_status_index',
        );
    }

    private static async function assertForceIndex(
        string $index,
    ): Awaitable<void> {
        $db = await self::database();
        self::assertSame(
            1,
            await Models\DbtHintPost::query($db)
                ->forceIndex($index)
                ->where(#user_id, 1)
                ->count(),
        );
    }

    private static async function database(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->getSchemaBuilder()->create(
            'dbt_hint_posts',
            (Blueprint $table) ==> {
                $table->id();
                $table->integer('user_id')->index();
                $table->integer('status')->index();
            },
        );
        await Models\DbtHintPost::insertMany(
            vec[
                shape('user_id' => 1, 'status' => 1),
                shape('user_id' => 2, 'status' => 1),
            ],
            $db,
        );
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_sqlite_index_hint_test(
): Awaitable<void> {
    await (new DatabaseSqliteIndexHintTest())->run();
}
