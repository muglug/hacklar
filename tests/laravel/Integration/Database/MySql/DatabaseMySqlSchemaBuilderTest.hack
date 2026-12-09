namespace Hacklar\Test\Laravel\Integration\Database\MySql;

use namespace HH\Lib\C;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Query\Expression;
use type Illuminate\Database\Schema\Blueprint;

/**
 * Port of laravel/framework tests/Integration/Database/MySql/DatabaseMySqlSchemaBuilderTest.php.
 *
 * Runs on the MySQL test connection in make test-mysql. The
 * information_schema lookup is a raw select with bound values, since
 * the typed query builder only queries generated tables, and the tables
 * are named dbt_msb_* so they do not collide with other suites.
 */
final class DatabaseMySqlSchemaBuilderTest extends TestCase {
    public async function testAddCommentToTable(): Awaitable<void> {
        $db = await \App\connect();
        $schema = $db->getSchemaBuilder();
        await $schema->dropIfExists('dbt_msb_users');
        await $schema->create('dbt_msb_users', (Blueprint $table) ==> {
            $table->id();
            $table->comment('This is a comment');
        });

        $tableInfo = await $db->selectOne(
            Sql::raw(
                'SELECT table_comment AS table_comment FROM information_schema.tables WHERE table_schema = ',
            )
                ->then(Sql::value($db->getDatabaseName()))
                ->then(Sql::raw(' AND table_name = '))
                ->then(Sql::value('dbt_msb_users')),
        );

        self::assertSame(
            'This is a comment',
            $tableInfo['table_comment'] ?? null,
        );
        await $schema->drop('dbt_msb_users');
    }

    public async function testGetRawIndex(): Awaitable<void> {
        $db = await \App\connect();
        $schema = $db->getSchemaBuilder();
        await $schema->dropIfExists('dbt_msb_table');
        await $schema->create('dbt_msb_table', (Blueprint $table) ==> {
            $table->id();
            $table->timestamps();
            $table->rawIndex(
                new Expression(Sql::raw('(year(created_at))')),
                'table_raw_index',
            );
        });

        $indexes = await $schema->getIndexes('dbt_msb_table');
        $index =
            C\find($indexes, $index ==> $index['name'] === 'table_raw_index');
        self::assertSame(vec[], $index['columns'] ?? null);
        await $schema->drop('dbt_msb_table');
    }
}

<<__EntryPoint>>
async function laravel_integration_database_mysql_database_mysql_schema_builder_test(
): Awaitable<void> {
    await (new DatabaseMySqlSchemaBuilderTest())->run();
}
