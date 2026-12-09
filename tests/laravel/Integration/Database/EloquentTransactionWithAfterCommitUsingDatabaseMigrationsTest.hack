namespace Hacklar\Test\Laravel\Integration\Database;

use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentTransactionWithAfterCommitUsingDatabaseMigrationsTest.php.
 *
 * Runs EloquentTransactionWithAfterCommitTests with DatabaseMigrations'
 * behaviour: the table is migrated into a fresh in-memory SQLite database
 * before each test, with no wrapping test transaction.
 */
final class EloquentTransactionWithAfterCommitUsingDatabaseMigrationsTest
    extends TestCase {
    use EloquentTransactionWithAfterCommitTests;

    <<__Override>>
    protected async function connection(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_tac_users (id INTEGER PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL, email VARCHAR(255) NOT NULL UNIQUE, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ));
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_transaction_with_after_commit_using_database_migrations_test(
): Awaitable<void> {
    await (
        new EloquentTransactionWithAfterCommitUsingDatabaseMigrationsTest()
    )->run();
}
