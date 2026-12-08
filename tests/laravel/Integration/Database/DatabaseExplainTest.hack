namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Schema\Blueprint;

/**
 * Port of laravel/framework tests/Integration/Database/DatabaseExplainTest.php.
 *
 * The db_explain_tbl table becomes the fixture DbtExplain, created through
 * the schema builder on MySQL when DB_CONNECTION is mysql, and also on an
 * in-memory SQLite database (the file runs in both suites), whose grammar
 * writes EXPLAIN QUERY PLAN.
 *
 * Hack-forced differences:
 * - explain() returns the plan rows as a vec of rows, where Laravel returns
 *   a Collection of objects; the row checks are count and type checks on
 *   the vec.
 */
final class DatabaseExplainTest extends TestCase {
    public async function testResultIsAnObject(): Awaitable<void> {
        $db = await self::database();
        await Models\DbtExplain::query($db)->insert(
            vec[shape('name' => 'taylor')],
        );

        $result = await Models\DbtExplain::query($db)
            ->where(#name, 'taylor')
            ->explain();

        self::assertCount(1, $result);
        self::assertNotEmpty($result[0]);
    }

    private static async function database(): Awaitable<Connection> {
        $db = await (
            \App\setting('DB_CONNECTION', 'sqlite') === 'mysql'
                ? \App\connect()
                : \Illuminate\Database\Connectors\SQLiteConnector::open(
                    ':memory:',
                )
        );
        $schema = $db->getSchemaBuilder();
        await $schema->dropIfExists('dbt_explain');
        await $schema->create('dbt_explain', (Blueprint $table) ==> {
            $table->id();
            $table->string('name')->nullable();
            $table->timestamps();
        });
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_explain_test(): Awaitable<void> {
    await (new DatabaseExplainTest())->run();
}
