namespace Hacklar\Test\Laravel\Integration\Database\Sqlite;

use type Hacklar\Sql;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Schema\Grammars\Grammar;

/**
 * Port of laravel/framework tests/Integration/Database/Sqlite/SchemaBuilderSchemaNameTest.php.
 *
 * Upstream's subclass only requires SQLite. Here it opens the two
 * connections the base cases run on: an in-memory database with a second
 * in-memory database attached as my_schema, without a prefix and with the
 * "example_" prefix and prefix_indexes, which the schema grammar takes as
 * its configuration.
 */
final class SchemaBuilderSchemaNameTest
    extends
        \Hacklar\Test\Laravel\Integration\Database\SchemaBuilderSchemaNameTest {
    <<__Override>>
    protected async function connection(bool $prefixed): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->statement(
            Sql::raw('attach database \':memory:\' as my_schema'),
        );
        if ($prefixed) {
            $db->setTablePrefix('example_');
            $db->setSchemaGrammar(Grammar::for(
                \Hacklar\Dialect::SQLITE,
                shape('prefix' => 'example_', 'prefix_indexes' => true),
            ));
        }
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_sqlite_schema_builder_schema_name_test(
): Awaitable<void> {
    await (new SchemaBuilderSchemaNameTest())->run();
}
