namespace Hacklar\Test\Laravel\Integration\Database\MySql;

use namespace HH\Lib\{C, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Schema\{Blueprint, Builder};

/**
 * Port of laravel/framework tests/Integration/Database/MySql/DatabaseMySqlSchemaBuilderAlterTableWithEnumTest.php.
 *
 * Runs on the MySQL test connection in make test-mysql; the users table
 * is dbt_enum_users. The shared test database holds other suites' tables
 * as well as migrations, so testGetTablesAndColumnListing checks that the
 * table is listed and that creating posts adds exactly one table, instead
 * of Laravel's exact counts of 2 and 3.
 */
final class DatabaseMySqlSchemaBuilderAlterTableWithEnumTest extends TestCase {
    public async function testRenameColumnOnTableWithEnum(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->table('dbt_enum_users', (Blueprint $table) ==> {
            $table->renameColumn('name', 'username');
        });

        self::assertTrue(
            await $schema->hasColumn('dbt_enum_users', 'username'),
        );
        await $schema->drop('dbt_enum_users');
    }

    public async function testChangeColumnOnTableWithEnum(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->table('dbt_enum_users', (Blueprint $table) ==> {
            $table->unsignedInteger('age')->change();
        });

        self::assertSame(
            'int',
            await $schema->getColumnType('dbt_enum_users', 'age'),
        );
        await $schema->drop('dbt_enum_users');
    }

    public async function testGetTablesAndColumnListing(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->dropIfExists('dbt_enum_posts');
        $tables = await $schema->getTables();
        self::assertContains(
            'dbt_enum_users',
            Vec\map($tables, $table ==> $table['name']),
        );

        $columns = await $schema->getColumnListing('dbt_enum_users');
        foreach (vec['id', 'name', 'age', 'color'] as $column) {
            self::assertContains($column, $columns);
        }

        await $schema->create('dbt_enum_posts', (Blueprint $table) ==> {
            $table->integer('id');
            $table->string('title');
        });
        self::assertCount(C\count($tables) + 1, await $schema->getTables());
        await $schema->drop('dbt_enum_posts');
        await $schema->drop('dbt_enum_users');
    }

    private static async function schema(): Awaitable<Builder> {
        $db = await \App\connect();
        $schema = $db->getSchemaBuilder();
        await $schema->dropIfExists('dbt_enum_users');
        await $schema->create('dbt_enum_users', (Blueprint $table) ==> {
            $table->integer('id');
            $table->string('name');
            $table->string('age');
            $table->enum('color', vec['red', 'blue']);
        });
        return $schema;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_mysql_database_mysql_schema_builder_alter_table_with_enum_test(
): Awaitable<void> {
    await (new DatabaseMySqlSchemaBuilderAlterTableWithEnumTest())->run();
}
