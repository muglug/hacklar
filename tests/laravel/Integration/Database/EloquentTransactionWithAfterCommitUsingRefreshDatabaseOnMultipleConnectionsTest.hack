namespace Hacklar\Test\Laravel\Integration\Database;

use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\TestTransaction;
use type HH\Lib\Ref;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentTransactionWithAfterCommitUsingRefreshDatabaseOnMultipleConnectionsTest.php.
 *
 * As EloquentTransactionWithAfterCommitUsingRefreshDatabaseTest, with a
 * second in-memory SQLite connection whose test transaction wraps the
 * default one's, as connectionsToTransact() [null, 'second'] does.
 */
final class EloquentTransactionWithAfterCommitUsingRefreshDatabaseOnMultipleConnectionsTest
    extends TestCase {
    use EloquentTransactionWithAfterCommitTests;

    private ?Connection $db = null;
    private ?Connection $second = null;

    <<__Override>>
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        $db = await SQLiteConnector::open(':memory:');
        $second = await SQLiteConnector::open(':memory:');
        foreach (vec[$db, $second] as $connection)
            await $connection->execute(Sql::raw(
                'CREATE TABLE dbt_tac_users (id INTEGER PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL, email VARCHAR(255) NOT NULL UNIQUE, created_at DATETIME NULL, updated_at DATETIME NULL)',
            ));
        $this->db = $db;
        $this->second = $second;
        await parent::runTest(async () ==> {
            await (TestTransaction::scope($second))(async () ==> {
                await (TestTransaction::scope($db))($test);
            });
        });
    }

    <<__Override>>
    protected async function connection(): Awaitable<Connection> {
        return $this->db as nonnull;
    }

    public async function testAfterCommitCallbacksAreCalledCorrectlyWhenNoAppTransaction(
    ): Awaitable<void> {
        $db = await $this->connection();
        $called = new Ref(false);

        await $db->afterCommit(async () ==> {
            $called->value = true;
        });

        self::assertTrue($called->value);
    }

    public async function testAfterCommitCallbacksAreCalledWithWrappingTransactionsCorrectly(
    ): Awaitable<void> {
        $db = await $this->connection();
        $second = $this->second as nonnull;
        $calls = new Ref(vec[]);

        await $db->transaction(async $_ ==> {
            await $db->afterCommit(async () ==> {
                $calls->value[] = 'first transaction callback';
            });
            await $second->transaction(async $_ ==> {
                await $second->afterCommit(async () ==> {
                    $calls->value[] = 'second transaction callback';
                });
            });
        });

        self::assertSame(
            vec['second transaction callback', 'first transaction callback'],
            $calls->value,
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_transaction_with_after_commit_using_refresh_database_on_multiple_connections_test(
): Awaitable<void> {
    await (
        new EloquentTransactionWithAfterCommitUsingRefreshDatabaseOnMultipleConnectionsTest()
    )->run();
}
