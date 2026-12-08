namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Schema\{Blueprint, MySqlBuilder};
use type Illuminate\Database\Schema\Grammars\MySqlGrammar;

/**
 * Port of laravel/framework tests/Database/DatabaseMySQLSchemaBuilderTest.php.
 *
 * The connection double that checks the compiled statements becomes a
 * real MySQL connection with the table prefix prefix_: the table is
 * created, then MySqlBuilder checks it exists and lists its columns. The file runs
 * in the MySQL suite and returns early on SQLite.
 */
final class DatabaseMySQLSchemaBuilderTest extends TestCase {
    public async function testHasTable(): Awaitable<void> {
        if (!self::mysql()) return;
        await self::withPrefixedTable(async $db ==> {
            $builder = new MySqlBuilder(
                $db,
                new MySqlGrammar(shape('prefix' => 'prefix_')),
            );

            self::assertTrue(await $builder->hasTable('table'));
        });
    }

    public async function testGetColumnListing(): Awaitable<void> {
        if (!self::mysql()) return;
        await self::withPrefixedTable(async $db ==> {
            $builder = new MySqlBuilder(
                $db,
                new MySqlGrammar(shape('prefix' => 'prefix_')),
            );

            self::assertEquals(
                vec['column'],
                await $builder->getColumnListing('table'),
            );
        });
    }

    private static function mysql(): bool {
        return \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
    }

    private static async function withPrefixedTable(
        (function(Connection): Awaitable<void>) $test,
    ): Awaitable<void> {
        $db = await \App\connect();
        $db->setTablePrefix('prefix_');
        $schema = $db->getSchemaBuilder();
        await $schema->dropIfExists('table');
        await $schema->create('table', (Blueprint $table) ==> {
            $table->integer('column');
        });
        try {
            await $test($db);
        } finally {
            await $schema->dropIfExists('table');
            $db->setTablePrefix('');
        }
    }
}

<<__EntryPoint>>
async function laravel_database_mysql_schema_builder_test(): Awaitable<void> {
    await (new DatabaseMySQLSchemaBuilderTest())->run();
}
