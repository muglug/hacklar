namespace Illuminate\Database;

use namespace HH\Lib\{C, Vec};

/**
 * Laravel's DatabaseTransactionsManager: the open transaction levels of
 * every connection and the after-commit and after-rollback callbacks
 * registered on them. Laravel keeps the records in Collections; vecs are
 * used here, and the methods that run callbacks are async.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's testing manager extends it. */
class DatabaseTransactionsManager {
    protected vec<DatabaseTransactionRecord> $committedTransactions;
    protected vec<DatabaseTransactionRecord> $pendingTransactions;
    protected dict<string, ?DatabaseTransactionRecord> $currentTransaction =
        dict[];

    // Create a new database transactions manager instance.
    public function __construct() {
        $this->committedTransactions = vec[];
        $this->pendingTransactions = vec[];
    }

    public function begin(string $connection, int $level): void {
        $newTransaction = new DatabaseTransactionRecord(
            $connection,
            $level,
            $this->currentTransaction[$connection] ?? null,
        );
        $this->pendingTransactions[] = $newTransaction;
        $this->currentTransaction[$connection] = $newTransaction;
    }

    // Moves the committed levels to the committed list, and runs their
    // callbacks once the outermost transaction commits.
    public async function commit(
        string $connection,
        int $levelBeingCommitted,
        int $newTransactionLevel,
    ): Awaitable<vec<DatabaseTransactionRecord>> {
        $this->stageTransactions($connection, $levelBeingCommitted);
        $current = $this->currentTransaction[$connection] ?? null;
        if ($current is nonnull)
            $this->currentTransaction[$connection] = $current->parent;
        if (
            !$this->afterCommitCallbacksShouldBeExecuted(
                $newTransactionLevel,
            ) &&
            $newTransactionLevel !== 0
        ) return vec[];
        $this->pendingTransactions = Vec\filter(
            $this->pendingTransactions,
            $transaction ==> !(
                $transaction->connection === $connection &&
                $transaction->level >= $levelBeingCommitted
            ),
        );
        $forThisConnection = Vec\filter(
            $this->committedTransactions,
            $transaction ==> $transaction->connection === $connection,
        );
        $this->committedTransactions = Vec\filter(
            $this->committedTransactions,
            $transaction ==> $transaction->connection !== $connection,
        );
        foreach ($forThisConnection as $transaction)
            await $transaction->executeCallbacks();
        return $forThisConnection;
    }

    public function stageTransactions(
        string $connection,
        int $levelBeingCommitted,
    ): void {
        $matches = (DatabaseTransactionRecord $transaction) ==>
            $transaction->connection === $connection &&
            $transaction->level >= $levelBeingCommitted;
        $this->committedTransactions = Vec\concat(
            $this->committedTransactions,
            Vec\filter($this->pendingTransactions, $matches),
        );
        $this->pendingTransactions = Vec\filter(
            $this->pendingTransactions,
            $transaction ==> !$matches($transaction),
        );
    }

    public async function rollback(
        string $connection,
        int $newTransactionLevel,
    ): Awaitable<void> {
        if ($newTransactionLevel === 0) {
            await $this->removeAllTransactionsForConnection($connection);
            return;
        }
        $this->pendingTransactions = Vec\filter(
            $this->pendingTransactions,
            $transaction ==> !(
                $transaction->connection === $connection &&
                $transaction->level > $newTransactionLevel
            ),
        );
        $current = $this->currentTransaction[$connection] ?? null;
        while ($current is nonnull && $current->level > $newTransactionLevel) {
            await $this->removeCommittedTransactionsThatAreChildrenOf($current);
            await $current->executeCallbacksForRollback();
            $current = $current->parent;
            $this->currentTransaction[$connection] = $current;
        }
    }

    protected async function removeAllTransactionsForConnection(
        string $connection,
    ): Awaitable<void> {
        $transactions = Vec\filter(
            $this->committedTransactions,
            $transaction ==> $transaction->connection === $connection,
        );
        $transaction = $this->currentTransaction[$connection] ?? null;
        while ($transaction is nonnull) {
            $transactions[] = $transaction;
            $transaction = $transaction->parent;
        }
        foreach (
            Vec\sort_by($transactions, $transaction ==> -$transaction->level) as
                $transaction
        )
            await $transaction->executeCallbacksForRollback();
        $this->currentTransaction[$connection] = null;
        $this->pendingTransactions = Vec\filter(
            $this->pendingTransactions,
            $transaction ==> $transaction->connection !== $connection,
        );
        $this->committedTransactions = Vec\filter(
            $this->committedTransactions,
            $transaction ==> $transaction->connection !== $connection,
        );
    }

    protected async function removeCommittedTransactionsThatAreChildrenOf(
        DatabaseTransactionRecord $transaction,
    ): Awaitable<void> {
        $isChild = (DatabaseTransactionRecord $committed) ==>
            $committed->connection === $transaction->connection &&
            $committed->parent === $transaction;
        $removed = Vec\filter($this->committedTransactions, $isChild);
        $this->committedTransactions = Vec\filter(
            $this->committedTransactions,
            $committed ==> !$isChild($committed),
        );
        foreach ($removed as $child)
            await $this->removeCommittedTransactionsThatAreChildrenOf($child);
        foreach ($removed as $child)
            await $child->executeCallbacksForRollback();
    }

    // Registers the callback on the innermost pending transaction, or runs
    // it now when there is none.
    public async function addCallback(
        TransactionCallback $callback,
    ): Awaitable<void> {
        $current = C\last($this->callbackApplicableTransactions());
        if ($current is nonnull) {
            $current->addCallback($callback);
            return;
        }
        await $callback();
    }

    public function addCallbackForRollback(
        TransactionCallback $callback,
    ): void {
        C\last($this->callbackApplicableTransactions())
            ?->addCallbackForRollback($callback);
    }

    public function callbackApplicableTransactions(
    ): vec<DatabaseTransactionRecord> {
        return $this->pendingTransactions;
    }

    public function afterCommitCallbacksShouldBeExecuted(int $level): bool {
        return $level === 0;
    }

    public function getPendingTransactions(): vec<DatabaseTransactionRecord> {
        return $this->pendingTransactions;
    }

    public function getCommittedTransactions(): vec<DatabaseTransactionRecord> {
        return $this->committedTransactions;
    }
}
