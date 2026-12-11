namespace Illuminate\Foundation\Testing;

use namespace HH\Lib\Vec;
use type Illuminate\Database\DatabaseTransactionRecord;

/**
 * Laravel's testing DatabaseTransactionsManager: a transactions manager
 * for tests that wrap each test in a transaction on the given connections.
 * Those wrapping transactions do not hold after-commit callbacks, so a
 * callback registered inside only the wrapping transaction runs at once,
 * and callbacks run when a transaction commits to level 1 (the wrapper).
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class DatabaseTransactionsManager
    extends \Illuminate\Database\DatabaseTransactionsManager {
    // Create a new database transaction manager instance.
    public function __construct(protected vec<string> $connectionsTransacting) {
        parent::__construct();
    }

    // Get the transactions that are applicable to callbacks: those after
    // the wrapping test transactions.
    <<__Override>>
    public function callbackApplicableTransactions(
    ): vec<DatabaseTransactionRecord> {
        return Vec\drop(
            $this->pendingTransactions,
            \HH\Lib\C\count($this->connectionsTransacting),
        );
    }

    // Determine if after commit callbacks should be executed for the given
    // transaction level.
    <<__Override>>
    public function afterCommitCallbacksShouldBeExecuted(int $level): bool {
        return $level === 1;
    }
}
