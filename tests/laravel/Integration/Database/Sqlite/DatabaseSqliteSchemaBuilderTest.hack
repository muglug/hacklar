namespace Hacklar\Test\Laravel\Integration\Database\Sqlite;

use namespace HH\Lib\{C, Vec};
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Query\Expression;
use type Illuminate\Database\Schema\{Blueprint, Builder};

/**
 * Port of laravel/framework
 * tests/Integration/Database/Sqlite/DatabaseSqliteSchemaBuilderTest.php.
 *
 * Each test opens an in-memory SQLite connection and creates the users
 * table itself; there is no migrations table, so getTables() lists one
 * table fewer than Laravel's. The enum column is left out of the users
 * table (enum check constraints are not ported).
 */
final class DatabaseSqliteSchemaBuilderTest extends TestCase {
    private static async function database(): Awaitable<(Connection, Builder)> {
        $connection = await SQLiteConnector::open(':memory:');
        $schema = $connection->getSchemaBuilder();
        await $schema->create('users', (Blueprint $table) ==> {
            $table->integer('id');
            $table->string('name');
            $table->string('age');
        });
        return tuple($connection, $schema);
    }

    public async function testGetTablesAndColumnListing(): Awaitable<void> {
        list($_, $schema) = await self::database();
        $tables = await $schema->getTables();

        self::assertCount(1, $tables);
        self::assertEquals(vec['users'], Vec\map($tables, $t ==> $t['name']));

        $columns = await $schema->getColumnListing('users');

        foreach (vec['id', 'name', 'age'] as $column) {
            self::assertContains($column, $columns);
        }

        await $schema->create('posts', (Blueprint $table) ==> {
            $table->integer('id');
            $table->string('title');
        });
        $tables = await $schema->getTables();
        self::assertCount(2, $tables);
        await $schema->drop('posts');
        self::assertCount(1, await $schema->getTables());
    }

    // Added: the pre-3.37 table listing reads sqlite_master and is
    // processed into the same rows.
    public async function testLegacyTablesListing(): Awaitable<void> {
        list($connection, $_) = await self::database();
        $grammar = $connection->getSchemaGrammar();
        invariant(
            $grammar is \Illuminate\Database\Schema\Grammars\SQLiteGrammar,
            'Expected the SQLite schema grammar',
        );
        $tables = $connection->getPostProcessor()->processTables(
            await $connection->selectFromWriteConnection(
                $grammar->compileLegacyTables('main'),
            ),
        );
        self::assertEquals(vec['users'], Vec\map($tables, $t ==> $t['name']));
        self::assertSame('main', $tables[0]['schema']);
    }

    public async function testGetViews(): Awaitable<void> {
        list($connection, $schema) = await self::database();
        await $connection->statement(
            Sql::raw("CREATE VIEW users_view\nAS\nSELECT name,age from users;"),
        );

        $tableView = await $schema->getViews();

        self::assertCount(1, $tableView);
        self::assertSame('users_view', $tableView[0]['name']);

        await $connection->statement(
            Sql::raw('DROP VIEW IF EXISTS users_view;'),
        );

        self::assertEmpty(await $schema->getViews());
    }

    public async function testGetRawIndex(): Awaitable<void> {
        list($_, $schema) = await self::database();
        await $schema->create('table', (Blueprint $table) ==> {
            $table->id();
            $table->timestamps();
            $table->rawIndex(
                new Expression(Sql::raw('(strftime("%%Y", created_at))')),
                'table_raw_index',
            );
        });

        $indexes = await $schema->getIndexes('table');
        $index = C\find($indexes, $i ==> $i['name'] === 'table_raw_index');

        self::assertNotNull($index);
        self::assertSame(vec[], ($index as nonnull)['columns']);
    }
}

<<__EntryPoint>>
async function integration_database_sqlite_schema_builder_test(
): Awaitable<void> {
    await (new DatabaseSqliteSchemaBuilderTest())->run();
}
