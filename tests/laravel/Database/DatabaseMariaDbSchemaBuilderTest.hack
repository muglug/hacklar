namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Schema\{Blueprint, MariaDbBuilder};
use type Illuminate\Database\Schema\Grammars\MariaDbGrammar;

/**
 * Port of laravel/framework tests/Database/DatabaseMariaDbSchemaBuilderTest.php.
 *
 * The connection double that checks the compiled statements becomes a
 * real MySQL connection with the table prefix prefix_: the table is
 * created, then MariaDbBuilder checks it exists. The file runs in the MySQL
 * suite and returns early on SQLite.
 *
 * Hack-forced differences:
 * - testGetColumnListing checks the compiled MariaDB statement for the
 *   prefixed table instead of running it: the suite's server is MySQL,
 *   whose information_schema lacks the column the statement reads.
 */
final class DatabaseMariaDbSchemaBuilderTest extends TestCase {
    public async function testHasTable(): Awaitable<void> {
        if (!self::mysql()) return;
        await self::withPrefixedTable(async $db ==> {
            $builder = new MariaDbBuilder(
                $db,
                new MariaDbGrammar(shape('prefix' => 'prefix_')),
            );

            self::assertTrue(await $builder->hasTable('table'));
        });
    }

    public function testGetColumnListing(): void {
        // The suite's server is MySQL, whose information_schema lacks the
        // check_constraints.table_name column MariaDB's statement reads, so
        // the prefixed statement is compiled rather than run.
        $grammar = new MariaDbGrammar(shape('prefix' => 'prefix_'));

        self::assertStringContainsString(
            "c.table_name = 'prefix_table'",
            $grammar->compileColumns(null, $grammar->getTablePrefix().'table')
                ->text(),
        );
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
async function laravel_database_mariadb_schema_builder_test(): Awaitable<void> {
    await (new DatabaseMariaDbSchemaBuilderTest())->run();
}
