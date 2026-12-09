namespace Hacklar\Test\Laravel\Integration\Database\Sqlite;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Schema\Blueprint;

/**
 * Port of laravel/framework tests/Integration/Database/Sqlite/DatabaseSqliteConnectionTest.php.
 *
 * json_table becomes the fixture DbtJsonRow over an in-memory SQLite
 * database, with an id column for the model's key. whereJsonContainsKey()
 * takes the column label and the path segments: 'json_col->foo->bar->0'
 * is the string segment '0', and 'json_col->foo->bar[0]' the integer 0.
 * The data provider becomes a loop over its rows.
 */
final class DatabaseSqliteConnectionTest extends TestCase {
    public async function testWhereJsonContainsKey(): Awaitable<void> {
        $cases = vec[
            tuple('string key', 4, vec['foo']),
            tuple('nested key exists', 2, vec['foo', 'bar']),
            tuple('string key missing', 0, vec['none']),
            tuple('integer key with arrow', 0, vec['foo', 'bar', '0']),
            tuple('integer key with braces', 1, vec['foo', 'bar', 0]),
            tuple('integer key missing', 0, vec['foo', 'bar', 1]),
            tuple('mixed keys', 1, vec['foo', 1, 'baz']),
            tuple('null value', 1, vec['bar']),
        ];
        foreach ($cases as list($name, $count, $path)) {
            $db = await self::database();
            self::assertSame(
                $count,
                await Models\DbtJsonRow::query($db)
                    ->whereJsonContainsKey(#json_col, $path)
                    ->count(),
                $name,
            );
        }
    }

    private static async function database(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->getSchemaBuilder()->create(
            'dbt_json_table',
            (Blueprint $table) ==> {
                $table->id();
                $table->json('json_col')->nullable();
            },
        );
        await Models\DbtJsonRow::insertMany(
            vec[
                shape('json_col' => '{"foo":{"bar":["baz"]}}'),
                shape('json_col' => '{"foo":{"bar":false}}'),
                shape('json_col' => '{"foo":{}}'),
                shape('json_col' => '{"foo":[{"bar":"bar"},{"baz":"baz"}]}'),
                shape('json_col' => '{"bar":null}'),
            ],
            $db,
        );
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_sqlite_connection_test(
): Awaitable<void> {
    await (new DatabaseSqliteConnectionTest())->run();
}
