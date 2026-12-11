namespace Hacklar\Test\Laravel\Integration\Pipeline;

use type HH\Lib\Ref;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Pipeline\Destination;
use type Illuminate\Database\{ConnectionDispatchedEvent, DatabaseManager};
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Events\{
    TransactionBeginning,
    TransactionCommitted,
    TransactionRolledBack,
};
use type Illuminate\Pipeline\Pipeline;
use type Illuminate\Support\Testing\Fakes\EventFake;

enum EnumForPipelineTransactionTest: string as string {
    DEFAULT = 'testing';
}

/**
 * Port of laravel/framework tests/Integration/Pipeline/PipelineTransactionTest.php.
 *
 * The container holds a DatabaseManager with two in-memory SQLite
 * connections, testing and testing2, both reporting to one event fake in
 * place of Event::fake(). Laravel's 'unit enum' data set passes the enum
 * case; a Hack enum case is its string value, so it is passed as is.
 */
final class PipelineTransactionTest extends TestCase {
    private static async function container(
        string $default = 'testing',
    ): Awaitable<(Container, EventFake<ConnectionDispatchedEvent>)> {
        $events = new EventFake<ConnectionDispatchedEvent>();
        $manager = new DatabaseManager();
        foreach (vec['testing', 'testing2'] as $name) {
            $connection = await SQLiteConnector::open(':memory:');
            $connection->setEventDispatcher($events);
            $manager->add($name, $connection, null);
        }
        $manager->setDefaultConnection($default);
        $container = new Container();
        $container->instance<DatabaseManager>($manager);
        return tuple($container, $events);
    }

    private static function pass(): (function(
        string,
        Destination<string, string>,
    ): Awaitable<string>) {
        return async ($value, $next) ==> await $next($value);
    }

    public async function testPipelineTransaction(): Awaitable<void> {
        list($container, $events) = await self::container();
        $result = await (new Pipeline<string, string>($container))
            ->withinTransaction()
            ->send('some string')
            ->through(vec[self::pass(), self::pass()])
            ->thenReturn();

        self::assertSame('some string', $result);
        $events->assertDispatchedTimes<TransactionBeginning>(1);
        $events->assertDispatchedTimes<TransactionCommitted>(1);
    }

    public static function transactionConnectionDataProvider(
    ): dict<string, (?string, string)> {
        return dict[
            'unit enum' =>
                tuple(EnumForPipelineTransactionTest::DEFAULT, 'testing'),
            'string' => tuple('testing', 'testing'),
            'null' => tuple(null, 'testing2'),
        ];
    }

    public async function testConnection(): Awaitable<void> {
        foreach (
            self::transactionConnectionDataProvider() as
                list($connection, $connectionName)
        ) {
            list($container, $events) = await self::container('testing2');
            $result = await (new Pipeline<string, string>($container))
                ->withinTransaction($connection)
                ->send('some string')
                ->through(vec[self::pass()])
                ->thenReturn();

            self::assertSame('some string', $result);
            $events->assertDispatched<TransactionBeginning>(
                $event ==> $event->connectionName === $connectionName,
            );
        }
    }

    public async function testExceptionThrownRollsBackTransaction(
    ): Awaitable<void> {
        list($container, $events) = await self::container();
        $finallyRan = new Ref(false);
        try {
            await (new Pipeline<string, string>($container))
                ->withinTransaction()
                ->send('some string')
                ->through(vec[
                    async (
                        string $_value,
                        Destination<string, string> $_next,
                    ) ==> {
                        throw new \Exception('I was thrown');
                    },
                ])
                ->finally(async $_ ==> {
                    $finallyRan->value = true;
                })
                ->thenReturn();
            self::fail('No exception was thrown');
        } catch (\Exception $_) {
        }

        self::assertTrue($finallyRan->value);
        $events->assertDispatched<TransactionBeginning>();
        $events->assertDispatched<TransactionRolledBack>();
    }
}

<<__EntryPoint>>
async function laravel_integration_pipeline_pipeline_transaction_test(
): Awaitable<void> {
    await (new PipelineTransactionTest())->run();
}
