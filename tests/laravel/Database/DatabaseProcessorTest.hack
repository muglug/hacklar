namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Query\Processors\Processor;

/**
 * Port of laravel/framework tests/Database/DatabaseProcessorTest.php.
 *
 * The PDO and connection doubles become an in-memory SQLite database: the
 * processor runs the insert on the connection and reads the id back.
 *
 * Hack-forced differences:
 * - processInsertGetId() takes the executor, the statement and the
 *   sequence, where Laravel takes the query builder and the bindings.
 */
final class DatabaseProcessorTest extends TestCase {
    public async function testInsertGetIdProcessing(): Awaitable<void> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        await $db->statement(
            Sql::raw('CREATE TABLE t (id INTEGER PRIMARY KEY, name TEXT)'),
        );
        $processor = new Processor();

        $result = await $processor->processInsertGetId(
            $db,
            Sql::raw('INSERT INTO t (name) VALUES ')
                ->then(Sql::value('foo')->parens()),
            'id',
        );

        self::assertSame(1, $result);
    }
}

<<__EntryPoint>>
async function laravel_database_processor_test(): Awaitable<void> {
    await (new DatabaseProcessorTest())->run();
}
