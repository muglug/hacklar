namespace Hacklar\Test\Laravel\Integration\Database;

use type Hacklar\Sql;
use type Hacklar\Test\Laravel\Foundation\Testing\DatabaseApplicationTestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Schema\Blueprint;
use type Illuminate\Foundation\Testing\{
    DatabaseTruncation,
    RefreshDatabaseState,
};

/**
 * Port of laravel/framework tests/Integration/Database/DatabaseTruncationTest.php.
 *
 * The posts and comments tables are created in the test, on the
 * application's in-memory SQLite connection, instead of in
 * afterRefreshingDatabase(); rows go in with raw inserts since the query
 * builder takes a model class. Truncation resets SQLite's AUTOINCREMENT
 * sequence for the tables it empties and skips tables already empty.
 */
final class DatabaseTruncationTest extends DatabaseApplicationTestCase {
    use DatabaseTruncation;

    <<__Override>>
    protected function tearDown(): void {
        RefreshDatabaseState::$migrated = false;
        static::$allTables = dict[];
    }

    private static async function insertGetId(
        Connection $db,
        string $table,
        string $column,
    ): Awaitable<int> {
        await $db->statement(
            Sql::raw('INSERT INTO ')
                ->then(Sql::identifier($table))
                ->then(Sql::raw(' ('))
                ->then(Sql::identifier($column))
                ->then(Sql::raw(") VALUES ('Laravel')")),
        );
        return (int)\Hacklar\Value::number(
            await $db->scalar(Sql::raw('SELECT last_insert_rowid()')),
        );
    }

    public async function testTruncateTables(): Awaitable<void> {
        $db = $this->getConnection();
        $schema = $db->getSchemaBuilder();
        await $schema->create('posts', (Blueprint $table) ==> {
            $table->id();
            $table->string('title');
        });
        await $schema->create('comments', (Blueprint $table) ==> {
            $table->id();
            $table->string('body');
        });
        await self::insertGetId($db, 'posts', 'title');
        await self::insertGetId($db, 'posts', 'title');
        await self::insertGetId($db, 'comments', 'body');
        await $db->statement(Sql::raw('DELETE FROM comments'));

        await $this->truncateTablesForAllConnections();

        self::assertSame(1, await self::insertGetId($db, 'posts', 'title'));
        self::assertSame(2, await self::insertGetId($db, 'comments', 'body'));
    }
}

<<__EntryPoint>>
async function laravel_integration_database_truncation_test(): Awaitable<void> {
    await (new DatabaseTruncationTest())->run();
}
