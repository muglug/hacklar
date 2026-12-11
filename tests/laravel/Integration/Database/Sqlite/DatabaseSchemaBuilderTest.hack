namespace Hacklar\Test\Laravel\Integration\Database\Sqlite;

use namespace HH\Lib\{C, Vec};
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Schema\{Blueprint, Builder, SQLiteBuilder};
use type Illuminate\Database\Schema\Grammars\{GrammarConfig, SQLiteGrammar};

/**
 * Port of laravel/framework
 * tests/Integration/Database/Sqlite/DatabaseSchemaBuilderTest.php.
 *
 * Connections are in-memory SQLite databases; the prefixed connections
 * become builders over a grammar configured with the prefix.
 *
 * testSchemaConnectionUsesTheNamedConnection checks Schema::connection()
 * on two managed connections, as the prefixed cases do with
 * Schema::connection('sqlite-with-prefix').
 *
 * Added: testRenameDropAndForeignKeyConstraints covers rename(),
 * dropIfExists(), dropAllViews(), getForeignKeys() and
 * withoutForeignKeyConstraints(), which the migrator relies on.
 *
 * Left out:
 * - testAlterTableAddForeignKeyWithPrefix,
 *   testAlterTableWithForeignKeyToTableNameThatNeedsQuoting,
 *   testAlterTableAddForeignKeyWithExpressionDefault: adding foreign keys
 *   or changing columns on an existing SQLite table needs the table
 *   rebuild, which is not ported (the grammar throws).
 */
final class DatabaseSchemaBuilderTest extends TestCase {
    private static async function schema(
        GrammarConfig $config = shape(),
    ): Awaitable<Builder> {
        $connection = await SQLiteConnector::open(':memory:');
        return new SQLiteBuilder($connection, new SQLiteGrammar($config));
    }

    public async function testDropAllTablesWorksWithForeignKeys(
    ): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('table1', (Blueprint $table) ==> {
            $table->integer('id');
            $table->string('name');
        });

        await $schema->create('table2', (Blueprint $table) ==> {
            $table->integer('id');
            $table->string('user_id');
            $table->foreign('user_id')->references('id')->on('table1');
        });

        self::assertTrue(await $schema->hasTable('table1'));
        self::assertTrue(await $schema->hasTable('table2'));

        await $schema->dropAllTables();

        self::assertFalse(await $schema->hasTable('table1'));
        self::assertFalse(await $schema->hasTable('table2'));
    }

    public async function testHasColumnAndIndexWithPrefixIndexDisabled(
    ): Awaitable<void> {
        $schema = await self::schema(
            shape('prefix' => 'example_', 'prefix_indexes' => false),
        );
        await $schema->create('table1', (Blueprint $table) ==> {
            $table->integer('id');
            $table->string('name')->index();
        });

        $indexes = Vec\map(
            await $schema->getIndexes('table1'),
            $index ==> $index['name'],
        );

        self::assertContains('table1_name_index', $indexes);
    }

    public async function testHasColumnAndIndexWithPrefixIndexEnabled(
    ): Awaitable<void> {
        $schema = await self::schema(
            shape('prefix' => 'example_', 'prefix_indexes' => true),
        );
        await $schema->create('table1', (Blueprint $table) ==> {
            $table->integer('id');
            $table->string('name')->index();
        });

        $indexes = Vec\map(
            await $schema->getIndexes('table1'),
            $index ==> $index['name'],
        );

        self::assertContains('example_table1_name_index', $indexes);
    }

    public async function testSchemaConnectionUsesTheNamedConnection(
    ): Awaitable<void> {
        $default = await SQLiteConnector::open(':memory:');
        $other = await SQLiteConnector::open(':memory:');
        $manager = new \Illuminate\Database\DatabaseManager();
        $manager->add('default', $default, null);
        $manager->add('other', $other, null);
        $app = new \Illuminate\Container\Container();
        $app->instance<\Illuminate\Database\DatabaseManager>($manager);
        $app->instance<\Illuminate\Database\Connection>($default);
        \Illuminate\Support\Facades\Facade::setFacadeApplication($app);
        try {
            await \Illuminate\Support\Facades\Schema::connection('other')
                ->create('table1', (Blueprint $table) ==> {
                    $table->integer('id');
                });

            self::assertTrue(await $other->getSchemaBuilder()
                ->hasTable('table1'));
            self::assertFalse(
                await $default->getSchemaBuilder()->hasTable('table1'),
            );
            self::assertFalse(
                await \Illuminate\Support\Facades\Schema::hasTable('table1'),
            );
            self::assertFalse(
                await \Illuminate\Support\Facades\Schema::connection(null)
                    ->hasTable('table1'),
            );
        } finally {
            \Illuminate\Support\Facades\Facade::setFacadeApplication(null);
        }
    }

    public async function testRenameDropAndForeignKeyConstraints(
    ): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('authors', (Blueprint $table) ==> {
            $table->id();
        });
        await $schema->create('books', (Blueprint $table) ==> {
            $table->id();
            $table->foreignId('author_id')->constrained();
        });

        $keys = await $schema->getForeignKeys('books');
        self::assertCount(1, $keys);
        self::assertSame('authors', $keys[0]['foreign_table']);
        self::assertSame(vec['author_id'], $keys[0]['columns']);
        self::assertSame(vec['id'], $keys[0]['foreign_columns']);

        await $schema->rename('books', 'novels');
        self::assertFalse(await $schema->hasTable('books'));
        self::assertTrue(await $schema->hasTable('novels'));

        $result = await $schema->withoutForeignKeyConstraints(async () ==> {
            await $schema->drop('authors');
            return 'dropped';
        });
        self::assertSame('dropped', $result);
        self::assertSame(
            vec['novels'],
            await $schema->getTableListing(null, false),
        );

        await $schema->getConnection()->statement(
            Sql::raw('create view novel_ids as select id from novels'),
        );
        self::assertTrue(await $schema->hasView('novel_ids'));
        await $schema->dropAllViews();
        self::assertEmpty(await $schema->getViews());

        await $schema->dropIfExists('novels');
        await $schema->dropIfExists('novels');
        self::assertTrue(C\is_empty(await $schema->getTables()));
    }
}

<<__EntryPoint>>
async function integration_database_sqlite_schema_builder_prefix_test(
): Awaitable<void> {
    await (new DatabaseSchemaBuilderTest())->run();
}
