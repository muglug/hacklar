namespace Illuminate\Foundation\Testing;

/**
 * Laravel's DatabaseTransactions: each test runs in a transaction that is
 * rolled back afterwards. A transaction here ends with its callback, so
 * setUp(), the test and tearDown() run inside it (see TestCase). As with
 * Laravel's DatabaseTransactionsManager, a transaction committed inside
 * the test runs its after-commit callbacks at once; callbacks registered
 * on the test's own transaction outside one, other than through
 * Connection::afterCommit(), are dropped with the rollback. Override
 * connectionsToTransact() for Laravel's $connectionsToTransact property.
 */
trait DatabaseTransactions
    implements \HackCompat\Testing\BeginsDatabaseTransaction {
    require extends TestCase;

    // Handle database transactions on the specified connections.
    public async function beginDatabaseTransaction(): Awaitable<void> {
        foreach ($this->connectionsToTransact() as $name)
            $this->wrapTestIn(
                \HackCompat\Testing\TestTransaction::scope(
                    $this->getConnection($name),
                ),
            );
    }

    // The database connections that should have transactions; null is
    // the default connection.
    protected function connectionsToTransact(): vec<?string> {
        return vec[null];
    }
}
