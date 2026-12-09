namespace Hacklar\Test\Laravel\Integration\Database;

use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\TestTransaction;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentTransactionWithAfterCommitUsingDatabaseTransactionsTest.php.
 *
 * Runs EloquentTransactionWithAfterCommitTests inside DatabaseTransactions's test
 * transaction (HackCompat\Testing\TestTransaction, the after-commit
 * baseline) over a file SQLite database (Laravel skips this variant on in-memory SQLite), created once, and rolls it back after each test.
 */
final class EloquentTransactionWithAfterCommitUsingDatabaseTransactionsTest
    extends TestCase {
    use EloquentTransactionWithAfterCommitTests;

    private ?Connection $db = null;

    <<__Override>>
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        $db = await SQLiteConnector::open(
            \sys_get_temp_dir().'/hacklar-tac-'.\getmypid().'.sqlite',
        );
        await $db->execute(Sql::raw(
            'CREATE TABLE IF NOT EXISTS dbt_tac_users (id INTEGER PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL, email VARCHAR(255) NOT NULL UNIQUE, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ));
        $this->db = $db;
        await parent::runTest(async () ==> {
            await (TestTransaction::scope($db))($test);
        });
    }

    <<__Override>>
    protected async function connection(): Awaitable<Connection> {
        return $this->db as nonnull;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_transaction_with_after_commit_using_database_transactions_test(
): Awaitable<void> {
    await (
        new EloquentTransactionWithAfterCommitUsingDatabaseTransactionsTest()
    )->run();
}
