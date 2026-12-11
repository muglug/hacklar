namespace Hacklar\Test\Laravel\Integration\Database\MariaDb;

use type Hacklar\Sql;
use type Illuminate\Database\Schema\Blueprint;

/**
 * Port of laravel/framework tests/Integration/Database/MariaDb/DatabaseMariaDbSchemaBuilderTest.php.
 *
 * Runs on a MariaDbConnection over the suite's MySQL server (see
 * MariaDbTestCase) in make test-mysql. The information_schema lookup is a
 * raw select with bound values, since the typed query builder only queries
 * generated tables, and the table is named dbt_msb_users so it does not
 * collide with other suites.
 *
 * Left out:
 * - testGetColumnsReportsJsonColumnsAsJson: it checks MariaDB's json alias
 *   for longtext with a json_valid() check constraint; MariaDbGrammar's
 *   column listing reads information_schema.check_constraints.table_name,
 *   which the MySQL server standing in does not have.
 */
final class DatabaseMariaDbSchemaBuilderTest extends MariaDbTestCase {
    public async function testAddCommentToTable(): Awaitable<void> {
        $db = await static::mariadb();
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
}

<<__EntryPoint>>
async function laravel_integration_database_mariadb_database_mariadb_schema_builder_test(
): Awaitable<void> {
    await (new DatabaseMariaDbSchemaBuilderTest())->run();
}
