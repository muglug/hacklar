namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Schema\Blueprint;

/**
 * Port of laravel/framework
 * tests/Database/DatabaseEloquentIntegrationWithTablePrefixTest.php.
 *
 * The users are the Eloquent builder fixtures' DbtEbUser (name in place
 * of email) on an in-memory connection with the prefix prefix_; rows go
 * in with raw SQL. Hack-forced difference: the typed query builder reads
 * the model's generated table and does not apply the connection's table
 * prefix (the schema builder and the grammars' wrapTable() do), so the
 * cloned-connection SQL checks read the query grammar's wrapTable(),
 * which is where Laravel's toSql() picks up the prefix; upstream's
 * select, insert, update and delete checks are all toSql() of a select,
 * so they are one check here.
 */
final class DatabaseEloquentIntegrationWithTablePrefixTest extends TestCase {
    private static async function connection(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        $db->setTablePrefix('prefix_');
        await $db->getSchemaBuilder()->create(
            'dbt_eb_users',
            (Blueprint $table) ==> {
                $table->increments('id');
                $table->string('name');
                $table->integer('parent_id')->nullable();
                $table->integer('votes')->default(0);
                $table->integer('balance')->default(0);
                $table->timestamps();
            },
        );
        return $db;
    }

    public async function testBasicModelHydration(): Awaitable<void> {
        $db = await self::connection();
        await $db->statement(Sql::raw(
            "INSERT INTO prefix_dbt_eb_users (name) VALUES ('taylorotwell'), ('abigailotwell')",
        ));

        $models = await Models\DbtEbUser::query($db)->fromQuery(
            Sql::raw('SELECT * FROM prefix_dbt_eb_users WHERE name = ')
                ->then(Sql::value('abigailotwell')),
        );

        self::assertCount(1, $models);
        self::assertSame('abigailotwell', $models[0]->name);
    }

    public async function testTablePrefixWithClonedConnection(
    ): Awaitable<void> {
        $originalConnection = await self::connection();
        $originalPrefix = $originalConnection->getTablePrefix();
        $clonedConnection = clone $originalConnection;
        $clonedConnection->setTablePrefix('cloned_');

        self::assertSame(
            $originalPrefix,
            $originalConnection->getTablePrefix(),
        );
        self::assertSame('cloned_', $clonedConnection->getTablePrefix());

        $schema = $clonedConnection->getSchemaBuilder();
        await $schema->create('test_table', (Blueprint $table) ==> {
            $table->increments('id');
            $table->string('name');
        });
        self::assertTrue(await $schema->hasTable('test_table'));
        self::assertNotNull(await $clonedConnection->selectOne(
            Sql::raw(
                "SELECT name FROM sqlite_master WHERE name = 'cloned_test_table'",
            ),
        ));
        self::assertSame(
            '`cloned_test_table`',
            $clonedConnection->getQueryGrammar()
                ->wrapTable('test_table')
                ->text(),
        );
        await $schema->drop('test_table');
    }

    public async function testQueryGrammarUsesCorrectPrefixAfterCloning(
    ): Awaitable<void> {
        $originalConnection = await self::connection();
        $clonedConnection = clone $originalConnection;
        $clonedConnection->setTablePrefix('new_prefix_');

        self::assertSame(
            '`new_prefix_users`',
            $clonedConnection->getQueryGrammar()->wrapTable('users')->text(),
        );
        self::assertSame(
            '`prefix_users`',
            $originalConnection->getQueryGrammar()->wrapTable('users')->text(),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_integration_with_table_prefix_test(
): Awaitable<void> {
    await (new DatabaseEloquentIntegrationWithTablePrefixTest())->run();
}
