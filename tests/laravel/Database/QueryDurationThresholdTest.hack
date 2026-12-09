namespace Hacklar\Test\Laravel\Database;

use namespace HH\Lib\Vec;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Database/QueryDurationThresholdTest.php.
 *
 * logQuery() takes the checked statement and its time in milliseconds,
 * and the threshold is a number of milliseconds: Laravel's CarbonInterval
 * and DateTime thresholds become their millisecond count.
 *
 * Left out:
 * - testItIsOnlyCalledOnceWhenGivenDateTime: there is no
 *   Carbon::setTestNow() to make a DateTime threshold deterministic.
 */
final class QueryDurationThresholdTest extends TestCase {
    // Opening the connection runs setup statements, which count toward
    // the total; Laravel's test wraps a bare PDO instead.
    private static async function connection(): Awaitable<Connection> {
        $connection = await SQLiteConnector::open(':memory:');
        $connection->resetTotalQueryDuration();
        return $connection;
    }

    private static function log(
        Connection $connection,
        float $time,
        string $sql = 'xxxx',
    ): void {
        $statement = $sql === 'foo'
            ? Sql::raw('foo')
            : (
                $sql === 'bar'
                    ? Sql::raw('bar')
                    : ($sql === 'baz' ? Sql::raw('baz') : Sql::raw('xxxx'))
            );
        $connection->logQuery($statement, $time);
    }

    public async function testItCanHandleReachingADurationThresholdInTheDb(
    ): Awaitable<void> {
        $connection = await self::connection();
        $called = new Ref(0);
        $connection->whenQueryingForLongerThan(1.1, ($_, $_) ==> {
            $called->value++;
        });

        self::log($connection, 1.0);
        self::log($connection, 0.1);
        self::assertSame(0, $called->value);

        self::log($connection, 0.1);
        self::assertSame(1, $called->value);
    }

    public async function testItIsOnlyCalledOnce(): Awaitable<void> {
        $connection = await self::connection();
        $called = new Ref(0);
        $connection->whenQueryingForLongerThan(1, ($_, $_) ==> {
            $called->value++;
        });

        self::log($connection, 1.0);
        self::log($connection, 1.0);
        self::log($connection, 1.0);

        self::assertSame(1, $called->value);
    }

    public async function testItCanSpecifyMultipleHandlersWithTheSameIntervals(
    ): Awaitable<void> {
        $connection = await self::connection();
        $called = new Ref(dict[]);
        $connection->whenQueryingForLongerThan(1, ($_, $_) ==> {
            $called->value['a'] = true;
        });
        $connection->whenQueryingForLongerThan(1, ($_, $_) ==> {
            $called->value['b'] = true;
        });

        self::log($connection, 1.0);
        self::log($connection, 1.0);

        self::assertSame(dict['a' => true, 'b' => true], $called->value);
    }

    public async function testItCanSpecifyMultipleHandlersWithDifferentIntervals(
    ): Awaitable<void> {
        $connection = await self::connection();
        $called = new Ref(dict[]);
        $connection->whenQueryingForLongerThan(1, ($_, $_) ==> {
            $called->value['a'] = true;
        });
        $connection->whenQueryingForLongerThan(2, ($_, $_) ==> {
            $called->value['b'] = true;
        });

        self::log($connection, 1.0);
        self::log($connection, 1.0);
        self::assertSame(dict['a' => true], $called->value);

        self::log($connection, 1.0);
        self::assertSame(dict['a' => true, 'b' => true], $called->value);
    }

    public async function testItHasAccessToConnectionInHandler(
    ): Awaitable<void> {
        $connection = await self::connection();
        $name = new Ref<?string>(null);
        $connection->whenQueryingForLongerThan(1, ($handled, $_) ==> {
            $name->value = $handled->getName();
        });

        self::log($connection, 1.0);
        self::log($connection, 1.0);

        self::assertSame($connection->getName(), $name->value);
    }

    public async function testItHasSpecifyThresholdWithFloat(
    ): Awaitable<void> {
        $connection = await self::connection();
        $called = new Ref(false);
        $connection->whenQueryingForLongerThan(1.1, ($_, $_) ==> {
            $called->value = true;
        });

        self::log($connection, 1.1);
        self::assertFalse($called->value);

        self::log($connection, 0.1);
        self::assertTrue($called->value);
    }

    public async function testItHasSpecifyThresholdWithInt(): Awaitable<void> {
        $connection = await self::connection();
        $called = new Ref(false);
        $connection->whenQueryingForLongerThan(2, ($_, $_) ==> {
            $called->value = true;
        });

        self::log($connection, 1.1);
        self::assertFalse($called->value);

        self::log($connection, 1.0);
        self::assertTrue($called->value);
    }

    public async function testItCanResetTotalQueryDuration(): Awaitable<void> {
        $connection = await self::connection();

        self::log($connection, 1.1);
        self::assertSame(1.1, $connection->totalQueryDuration());
        self::log($connection, 1.1);
        self::assertSame(2.2, $connection->totalQueryDuration());

        $connection->resetTotalQueryDuration();
        self::assertSame(0.0, $connection->totalQueryDuration());
    }

    public async function testItCanRestoreAlreadyRunHandlers(
    ): Awaitable<void> {
        $connection = await self::connection();
        $called = new Ref(0);
        $connection->whenQueryingForLongerThan(1, ($_, $_) ==> {
            $called->value++;
        });

        for ($round = 1; $round <= 3; $round++) {
            if ($round > 1) $connection->allowQueryDurationHandlersToRunAgain();
            self::log($connection, 1.0);
            self::log($connection, 1.0);
            self::log($connection, 1.0);
            self::assertSame($round, $called->value);
        }
    }

    public async function testItCanAccessAllQueriesWhenQueryLoggingIsActive(
    ): Awaitable<void> {
        $connection = await self::connection();
        $connection->enableQueryLog();
        $queries = new Ref(vec[]);
        $connection->whenQueryingForLongerThan(2, ($handled, $event) ==> {
            $queries->value =
                Vec\map($handled->getQueryLog(), $entry ==> $entry['query']);
            $queries->value[] = $event->sql;
        });

        self::log($connection, 1.0, 'foo');
        self::log($connection, 1.0, 'bar');
        self::log($connection, 1.0, 'baz');

        self::assertSame(vec['foo', 'bar', 'baz'], $queries->value);
    }
}

<<__EntryPoint>>
async function laravel_query_duration_threshold_test(): Awaitable<void> {
    await (new QueryDurationThresholdTest())->run();
}
