namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Events\QueryExecuted;

/**
 * Port of laravel/framework tests/Database/DatabaseIntegrationTest.php.
 *
 * The statement is checked Sql with a bound value instead of a string and
 * a bindings array. Bindings are SQL scalars, so the bound true is 1.
 */
final class DatabaseIntegrationTest extends TestCase {
    public async function testQueryExecutedToRawSql(): Awaitable<void> {
        $connection = await SQLiteConnector::open(':memory:');
        $queryExecuted = new \HH\Lib\Ref<?QueryExecuted>(null);

        $connection->listen($query ==> {
            $queryExecuted->value = $query;
        });

        await $connection->select(Sql::raw('select ')->then(Sql::value(1)));

        $event = $queryExecuted->value;
        self::assertInstanceOf(QueryExecuted::class, $event);
        invariant($event is nonnull, 'The listener heard the query');
        self::assertSame('select ?', $event->sql);
        self::assertSame(vec[1], $event->bindings);
        self::assertSame('select 1', $event->toRawSql());
    }
}

<<__EntryPoint>>
async function laravel_database_integration_test(): Awaitable<void> {
    await (new DatabaseIntegrationTest())->run();
}
