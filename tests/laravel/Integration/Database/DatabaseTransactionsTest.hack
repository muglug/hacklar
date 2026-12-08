namespace Hacklar\Test\Laravel\Integration\Database;

use type HH\Lib\Ref;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\{Connection, DatabaseTransactionsManager};
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework
 * tests/Integration/Database/DatabaseTransactionsTest.php.
 *
 * Two in-memory SQLite connections share one DatabaseTransactionsManager,
 * as the application's connections share the container's. Callbacks are
 * registered on the connection running the transaction rather than
 * through the DB facade's default connection, which in Laravel reaches
 * the same shared manager. TestObjectForTransactions keeps its counters
 * in the object, as Hack closures capture by value.
 *
 * All cases are ported.
 */
final class DatabaseTransactionsTest extends TestCase {
    private static async function connections(
    ): Awaitable<(Connection, Connection)> {
        $manager = new DatabaseTransactionsManager();
        $default = await SQLiteConnector::open(':memory:');
        $default->setName('default')->setTransactionManager($manager);
        $second = await SQLiteConnector::open(':memory:');
        $second->setName('second_connection')->setTransactionManager($manager);
        return tuple($default, $second);
    }

    public async function testTransactionCallbacks(): Awaitable<void> {
        list($db, $_) = await self::connections();
        $first = new TestObjectForTransactions();
        $second = new TestObjectForTransactions();
        $third = new TestObjectForTransactions();

        await $db->transaction(async $_ ==> {
            await $db->afterCommit(async () ==> $first->handle());
            await $db->transaction(async $_ ==> {
                await $db->afterCommit(async () ==> $second->handle());
            });
        });

        self::assertTrue($first->ran);
        self::assertTrue($second->ran);
        self::assertSame(1, $first->runs);
        self::assertSame(1, $second->runs);
        self::assertFalse($third->ran);
    }

    public async function testTransactionCallbacksDoNotInterfereWithOneAnother(
    ): Awaitable<void> {
        list($db, $_) = await self::connections();
        $first = new TestObjectForTransactions();
        $second = new TestObjectForTransactions();
        $third = new TestObjectForTransactions();

        await $db->transaction(async $_ ==> {
            await $db->transaction(async $_ ==> {
                await $db->afterCommit(async () ==> $first->handle());
            });
            await $db->afterCommit(async () ==> $second->handle());
            try {
                await $db->transaction(async $_ ==> {
                    await $db->afterCommit(async () ==> $third->handle());
                    throw new \Exception();
                });
            } catch (\Exception $_) {
            }
        });

        self::assertTrue($first->ran);
        self::assertTrue($second->ran);
        self::assertSame(1, $first->runs);
        self::assertSame(1, $second->runs);
        self::assertFalse($third->ran);
    }

    public async function testTransactionsDoNotAffectDifferentConnections(
    ): Awaitable<void> {
        list($db, $other) = await self::connections();
        $first = new TestObjectForTransactions();
        $second = new TestObjectForTransactions();
        $third = new TestObjectForTransactions();

        await $db->transaction(async $_ ==> {
            await $db->transaction(async $_ ==> {
                await $db->afterCommit(async () ==> $second->handle());
            });
            await $db->afterCommit(async () ==> $first->handle());
            try {
                await $other->transaction(async $_ ==> {
                    await $other->afterCommit(async () ==> $third->handle());
                    throw new \Exception();
                });
            } catch (\Exception $_) {
            }
        });

        self::assertTrue($first->ran);
        self::assertTrue($second->ran);
        self::assertFalse($third->ran);
    }

    public async function testAfterRollbackCallbacksAreExecuted(
    ): Awaitable<void> {
        list($db, $_) = await self::connections();
        $afterCommitRan = new Ref(false);
        $afterRollbackRan = new Ref(false);

        try {
            await $db->transaction(async $_ ==> {
                await $db->afterCommit(async () ==> {
                    $afterCommitRan->value = true;
                });
                $db->afterRollBack(async () ==> {
                    $afterRollbackRan->value = true;
                });
                throw new \RuntimeException('rollback');
            });
        } catch (\RuntimeException $_) {
        }

        self::assertFalse($afterCommitRan->value);
        self::assertTrue($afterRollbackRan->value);
    }
}

final class TestObjectForTransactions {
    public bool $ran = false;
    public int $runs = 0;

    public function handle(): void {
        $this->ran = true;
        $this->runs++;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_transactions_test(
): Awaitable<void> {
    await (new DatabaseTransactionsTest())->run();
}
