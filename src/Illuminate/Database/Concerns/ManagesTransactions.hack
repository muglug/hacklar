namespace Illuminate\Database\Concerns;

use namespace HH\Lib\{C, Vec};
use namespace Illuminate\Database\Events;
use type Illuminate\Database\{
    Connection,
    DatabaseTransactionsManager,
    DeadlockException,
    TransactionCallback,
};

// A savepoint opened by beginTransaction() inside a transaction, with the
// after-commit callbacks registered before it.
type ManualSavepoint = shape('level' => int, 'callbacks' => int);

/**
 * Laravel's ManagesTransactions.
 *
 * transaction() takes an async callback that receives the
 * \Hacklar\Transaction; statements the callback runs through the
 * connection join it through the async context, so concurrent callers do
 * not. A nested call is a savepoint. Concurrency errors retry the whole
 * transaction up to $attempts times; inside a savepoint they are thrown
 * as DeadlockException, as Laravel does.
 *
 * beginTransaction(), commit() and rollBack() drive a transaction by hand
 * as Laravel's do. While a hand-driven transaction is open every
 * statement on the connection joins it, as every statement on Laravel's
 * PDO does. A level opened inside another is a savepoint named trans<N>.
 *
 * A lost connection while beginning reconnects and begins again; one
 * during commit or rollback marks the connection missing, so the next
 * transaction reconnects first, as Laravel does by discarding its PDO.
 * Those handlers run on the connection's serial queue, so a reconnector
 * must not run statements on the connection itself. The rollback of a
 * failed attempt happens before handleTransactionException() decides
 * whether to retry, as the transaction scope owns it.
 *
 * The transactions manager is optional, as in Laravel: when one is set it
 * records each level and afterCommit()/afterRollBack() register on it;
 * without one, afterCommit() registers on the open transaction (or runs
 * now) instead of throwing, and afterRollBack() is ignored outside one.
 */
trait ManagesTransactions {
    abstract public function dialect(): \Hacklar\Dialect;
    abstract public function getName(): string;
    abstract public function getPdo(): \Hacklar\Driver;
    abstract public function getQueryGrammar(
    ): \Illuminate\Database\Query\Grammars\Grammar;
    abstract protected function fireConnectionEvent(
        Events\ConnectionEvent $event,
    ): Awaitable<void>;
    abstract protected function schedule<T>(
        (function(): Awaitable<T>) $work,
    ): Awaitable<T>;
    abstract protected function newTransactionScope(): \Hacklar\Transaction;
    abstract protected function markBroken(): void;
    abstract protected function causedByConcurrencyError(\Throwable $e): bool;
    abstract protected function causedByLostConnection(\Throwable $e): bool;
    abstract public function reconnect(): Awaitable<void>;
    abstract public function reconnectIfMissingConnection(): Awaitable<void>;
    abstract protected function forgetLostConnection(): void;
    abstract protected function getElapsedTime(float $start): float;
    // The connection itself, for the callbacks that take it.
    abstract protected function connection(): Connection;

    protected ?DatabaseTransactionsManager $transactionsManager = null;
    // The transaction beginTransaction() opened, when none was open.
    protected ?\Hacklar\Transaction $manualTransaction = null;
    protected vec<ManualSavepoint> $manualSavepoints = vec[];
    protected vec<(function(Connection): void)> $beforeStartingTransaction =
        vec[];
    private vec<(num, \Illuminate\Database\TransactionDurationHandler)>
        $transactionDurationHandlers = vec[];
    private ?float $manualStartedAt = null;

    public async function transaction<T>(
        (function(\Hacklar\Transaction): Awaitable<T>) $callback,
        int $attempts = 1,
        bool $immediate = false,
    ): Awaitable<T> {
        invariant($attempts > 0, 'Transaction attempts must be positive');
        invariant(
            !$immediate || $this->dialect() === \Hacklar\Dialect::SQLITE,
            'BEGIN IMMEDIATE needs SQLite',
        );
        foreach ($this->beforeStartingTransaction as $before)
            $before($this->connection());
        $current = $this->currentTransaction();
        if ($current is nonnull) {
            $level = $this->transactionLevel() + 1;
            $this->transactionsManager?->begin($this->getName(), $level);
            await $this->fireConnectionEvent(
                new Events\TransactionBeginning($this->connection()),
            );
            try {
                $nested = await $current->savepoint($callback);
            } catch (\Throwable $error) {
                await $this->transactionsManager
                    ?->rollback($this->getName(), $level - 1);
                await $this->fireConnectionEvent(
                    new Events\TransactionRolledBack($this->connection()),
                );
                // A savepoint is never retried: a concurrency error there is
                // thrown as DeadlockException.
                await $this->handleTransactionException($error, 1, 1);
                throw $error;
            }
            await $this->transactionsManager
                ?->commit($this->getName(), $level, $level - 1);
            await $this->fireConnectionEvent(
                new Events\TransactionCommitted($this->connection()),
            );
            return $nested;
        }
        // Rollback events wait until the connection is released, so their
        // listeners may query it.
        $rollbacks = new \HH\Lib\Ref(0);
        await $this->reconnectIfMissingConnection();
        try {
            $result = await $this->runTransaction(
                $callback,
                $attempts,
                $immediate,
                $rollbacks,
            );
        } finally {
            for ($i = 0; $i < $rollbacks->value; $i++) {
                await $this->transactionsManager
                    ?->rollback($this->getName(), 0);
                await $this->fireConnectionEvent(
                    new Events\TransactionRolledBack($this->connection()),
                );
            }
        }
        // Release the connection before callbacks run, so a handler may start a
        // transaction of its own. A callback failure cannot roll back a commit.
        list($value, $committed) = $result;
        foreach ($committed->committedActions() as $action)
            await $action();
        await $this->transactionsManager?->commit($this->getName(), 1, 0);
        await $this->fireConnectionEvent(
            new Events\TransactionCommitted($this->connection()),
        );
        return $value;
    }

    private function runTransaction<T>(
        (function(\Hacklar\Transaction): Awaitable<T>) $callback,
        int $attempts,
        bool $immediate,
        \HH\Lib\Ref<int> $rollbacks,
    ): Awaitable<(T, \Hacklar\Transaction)> {
        return $this->schedule(async () ==> {
            for ($attempt = 1; ; $attempt++) {
                await $this->beginTransactionStatement($immediate);
                // Beginning may have reconnected, so the driver is read after.
                $driver = $this->getPdo();
                $tx = $this->newTransactionScope();
                $startedAt = (float)\microtime(true);
                $this->transactionsManager?->begin($this->getName(), 1);
                try {
                    // Listeners on the connection's own transaction events
                    // run inside the transaction, so their queries join it.
                    $value = await \Hacklar\ConnectionContext::using(
                        $driver,
                        $tx,
                        () ==> self::finishScope($tx, async $scope ==> {
                            await $this->fireConnectionEvent(
                                new Events\TransactionBeginning(
                                    $this->connection(),
                                ),
                            );
                            $inner = await $callback($scope);
                            await $this->fireConnectionEvent(
                                new Events\TransactionCommitting(
                                    $this->connection(),
                                ),
                            );
                            return $inner;
                        }),
                    );
                } catch (\Throwable $error) {
                    try {
                        await $driver->execute(\Hacklar\Sql::raw('ROLLBACK'));
                    } catch (\Throwable $rollback) {
                        // Short of a lost link, the connection's state is
                        // unknown after a failed rollback.
                        if (!$this->causedByLostConnection($rollback))
                            $this->markBroken();
                        await $this->handleRollBackException($rollback);
                    }
                    $rollbacks->value++;
                    $this->transactionFinished($startedAt, false);
                    await $this->handleTransactionException(
                        $error,
                        $attempt,
                        $attempts,
                    );
                    continue;
                }
                try {
                    await $driver->execute(\Hacklar\Sql::raw('COMMIT'));
                } catch (\Throwable $error) {
                    $rollbacks->value++;
                    $this->transactionFinished($startedAt, false);
                    await $this->handleCommitTransactionException(
                        $error,
                        $attempt,
                        $attempts,
                    );
                    continue;
                }
                $this->transactionFinished($startedAt, true);
                return tuple($value, $tx);
            }
        });
    }

    // Laravel's handleTransactionException(), after the failed attempt was
    // rolled back: a concurrency error inside an outer transaction is a
    // DeadlockException, one with attempts left returns to retry, and
    // anything else is rethrown.
    protected async function handleTransactionException(
        \Throwable $e,
        int $currentAttempt,
        int $maxAttempts,
    ): Awaitable<void> {
        $concurrency = $this->causedByConcurrencyError($e);
        if ($concurrency && $this->transactionLevel() >= 1)
            throw new DeadlockException(
                $e->getMessage(),
                0,
                $e is \Exception ? $e : null,
            );
        if ($concurrency && $currentAttempt < $maxAttempts) return;
        throw $e;
    }

    // Laravel's handleCommitTransactionException(): a concurrency error
    // with attempts left rolls back and returns to retry; a lost connection
    // is forgotten so the next transaction reconnects; then it rethrows.
    protected async function handleCommitTransactionException(
        \Throwable $e,
        int $currentAttempt,
        int $maxAttempts,
    ): Awaitable<void> {
        if ($this->causedByLostConnection($e)) {
            $this->forgetLostConnection();
            throw $e;
        }
        // A failed COMMIT may have ended the transaction already; the
        // commit error is the one to report.
        try {
            await $this->getPdo()->execute(\Hacklar\Sql::raw('ROLLBACK'));
        } catch (\Throwable $_) {
        }
        if (
            $this->causedByConcurrencyError($e) &&
            $currentAttempt < $maxAttempts
        )
            return;
        throw $e;
    }

    // Laravel's handleRollBackException(): a lost connection forgets the
    // open levels and the link, so the next transaction reconnects; the
    // error is rethrown.
    protected async function handleRollBackException(
        \Throwable $e,
    ): Awaitable<void> {
        if ($this->causedByLostConnection($e)) {
            $this->manualTransaction = null;
            $this->manualSavepoints = vec[];
            $this->forgetLostConnection();
            await $this->transactionsManager?->rollback($this->getName(), 0);
        }
        throw $e;
    }

    // Laravel's executeBeginTransactionStatement(): BEGIN on the driver, in
    // the grammar's form (SQLite's carries the transaction_mode), or BEGIN
    // IMMEDIATE when asked.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected function executeBeginTransactionStatement(
        bool $immediate = false,
    ): Awaitable<\HackCompat\QueryResult> {
        return $this->getPdo()->execute(
            $immediate
                ? \Hacklar\Sql::raw('BEGIN IMMEDIATE')
                : $this->getQueryGrammar()->compileBeginTransaction(),
        );
    }

    // Laravel's handleBeginTransactionException(): reconnects and begins
    // again when the link was lost, and rethrows anything else.
    protected async function handleBeginTransactionException(
        \Throwable $e,
        bool $immediate = false,
    ): Awaitable<void> {
        if (!$this->causedByLostConnection($e)) throw $e;
        await $this->reconnect();
        await $this->executeBeginTransactionStatement($immediate);
    }

    private async function beginTransactionStatement(
        bool $immediate,
    ): Awaitable<void> {
        try {
            await $this->executeBeginTransactionStatement($immediate);
        } catch (\Throwable $e) {
            await $this->handleBeginTransactionException($e, $immediate);
        }
    }

    private static async function finishScope<T>(
        \Hacklar\Transaction $scope,
        (function(\Hacklar\Transaction): Awaitable<T>) $callback,
    ): Awaitable<T> {
        try {
            $value = await $callback($scope);
        } finally {
            $failure = await $scope->finish();
        }
        if ($failure is nonnull) throw $failure;
        return $value;
    }

    // Registers a callback to run before each transaction begins.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function beforeStartingTransaction(
        (function(Connection): void) $callback,
    ): this {
        $this->beforeStartingTransaction[] = $callback;
        return $this;
    }

    // Starts a transaction, or a savepoint inside the open one.
    public async function beginTransaction(): Awaitable<void> {
        foreach ($this->beforeStartingTransaction as $before)
            $before($this->connection());
        await $this->createTransaction();
        $this->transactionsManager
            ?->begin($this->getName(), $this->transactionLevel());
        await $this->fireConnectionEvent(
            new Events\TransactionBeginning($this->connection()),
        );
    }

    protected async function createTransaction(): Awaitable<void> {
        $current = $this->currentTransaction();
        if ($current is null) {
            await $this->reconnectIfMissingConnection();
            await $this->schedule(
                () ==> $this->beginTransactionStatement(false),
            );
            $this->manualStartedAt = (float)\microtime(true);
            $this->manualTransaction = $this->newTransactionScope();
            return;
        }
        await $this->createSavepoint($current);
    }

    protected async function createSavepoint(
        \Hacklar\Transaction $current,
    ): Awaitable<void> {
        $level = $this->transactionLevel() + 1;
        await $current->execute(
            $this->getQueryGrammar()->compileSavepoint('trans'.$level),
        );
        $this->manualSavepoints[] = shape(
            'level' => $level,
            'callbacks' => $current->afterCommitMark(),
        );
    }

    // Commits the innermost hand-driven level: the transaction itself at
    // level one, or forgets the savepoint above it, as Laravel does.
    public async function commit(): Awaitable<void> {
        $levelBeingCommitted = $this->transactionLevel();
        if ($levelBeingCommitted === 0) return;
        if (!C\is_empty($this->manualSavepoints)) {
            $this->manualSavepoints = Vec\take(
                $this->manualSavepoints,
                C\count($this->manualSavepoints) - 1,
            );
        } else {
            $tx = $this->manualTransaction;
            invariant(
                $tx is nonnull,
                'commit() ends a transaction begun with beginTransaction()',
            );
            await $this->fireConnectionEvent(
                new Events\TransactionCommitting($this->connection()),
            );
            $failure = await $tx->finish();
            $this->manualTransaction = null;
            $driver = $this->getPdo();
            if ($failure is nonnull) {
                await $this->schedule(
                    () ==> $driver->execute(\Hacklar\Sql::raw('ROLLBACK')),
                );
                throw $failure;
            }
            await $this->schedule(
                () ==> $driver->execute(\Hacklar\Sql::raw('COMMIT')),
            );
            $this->manualFinished(true);
            foreach ($tx->committedActions() as $action)
                await $action();
        }
        await $this->transactionsManager?->commit(
            $this->getName(),
            $levelBeingCommitted,
            $this->transactionLevel(),
        );
        await $this->fireConnectionEvent(
            new Events\TransactionCommitted($this->connection()),
        );
    }

    // Rolls back to $toLevel, by default the level below the current one.
    // Only the levels beginTransaction() opened can be rolled back here.
    public async function rollBack(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?int $toLevel = null,
    ): Awaitable<void> {
        $level = $this->transactionLevel();
        $toLevel ??= $level - 1;
        if ($toLevel < 0 || $toLevel >= $level) return;
        await $this->performRollBack($toLevel);
        await $this->transactionsManager?->rollback($this->getName(), $toLevel);
        await $this->fireConnectionEvent(
            new Events\TransactionRolledBack($this->connection()),
        );
    }

    protected async function performRollBack(int $toLevel): Awaitable<void> {
        $savepoints = Vec\filter(
            $this->manualSavepoints,
            $savepoint ==> $savepoint['level'] > $toLevel,
        );
        $first = C\first($savepoints);
        $tx = $this->manualTransaction;
        if ($toLevel === 0 && $tx is nonnull) {
            await $tx->finish();
            $this->manualTransaction = null;
            $this->manualSavepoints = vec[];
            $driver = $this->getPdo();
            try {
                await $this->schedule(
                    () ==> $driver->execute(\Hacklar\Sql::raw('ROLLBACK')),
                );
            } catch (\Throwable $e) {
                $this->manualStartedAt = null;
                await $this->handleRollBackException($e);
            }
            $this->manualFinished(false);
            return;
        }
        $current = $this->currentTransaction();
        invariant(
            $first is nonnull &&
                $first['level'] === $toLevel + 1 &&
                $current is nonnull,
            'rollBack() returns to a level beginTransaction() opened',
        );
        await $current->execute(
            $this->getQueryGrammar()
                ->compileSavepointRollBack('trans'.($toLevel + 1)),
        );
        $current->discardAfterCommitSince($first['callbacks']);
        $this->manualSavepoints = Vec\filter(
            $this->manualSavepoints,
            $savepoint ==> $savepoint['level'] <= $toLevel,
        );
    }

    public function transactionLevel(): int {
        return ($this->currentTransaction()?->level() ?? 0) +
            C\count($this->manualSavepoints);
    }

    public function currentTransaction(): ?\Hacklar\Transaction {
        $scope = \Hacklar\ConnectionContext::current($this->getPdo());
        if ($scope is \Hacklar\Transaction) return $scope;
        return $this->manualTransaction?->currentTransaction();
    }

    public function withSavepointIfNeeded<T>(
        (function(): Awaitable<T>) $work,
    ): Awaitable<T> {
        $current = $this->currentTransaction();
        return $current is nonnull
            ? $current->withSavepointIfNeeded($work)
            : $work();
    }

    // Runs $callback after the current transaction commits, or now.
    public async function afterCommit(
        TransactionCallback $callback,
    ): Awaitable<void> {
        $manager = $this->transactionsManager;
        if ($manager is nonnull) {
            await $manager->addCallback($callback);
            return;
        }
        $current = $this->currentTransaction();
        if ($current is nonnull && !$current->isTestBaseline()) {
            $current->afterCommit($callback);
            return;
        }
        await $callback();
    }

    // Runs $callback if the current transaction rolls back; it needs a
    // transactions manager, as in Laravel.
    public function afterRollBack(TransactionCallback $callback): void {
        $this->transactionsManager?->addCallbackForRollback($callback);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setTransactionManager(
        DatabaseTransactionsManager $manager,
    ): this {
        $this->transactionsManager = $manager;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function unsetTransactionManager(): void {
        $this->transactionsManager = null;
    }

    // Calls $handler when a top-level transaction attempt commits or rolls
    // back after more than $threshold milliseconds, with the connection,
    // whether it committed, and its duration in milliseconds.
    public function whenTransactionRunsLongerThan(
        num $threshold,
        \Illuminate\Database\TransactionDurationHandler $handler,
    ): void {
        $this->transactionDurationHandlers[] = tuple($threshold, $handler);
    }

    private function manualFinished(bool $committed): void {
        $startedAt = $this->manualStartedAt;
        $this->manualStartedAt = null;
        if ($startedAt is nonnull)
            $this->transactionFinished($startedAt, $committed);
    }

    private function transactionFinished(
        float $startedAt,
        bool $committed,
    ): void {
        if (C\is_empty($this->transactionDurationHandlers)) return;
        $duration = $this->getElapsedTime($startedAt);
        foreach (
            $this->transactionDurationHandlers as list($threshold, $handler)
        )
            if ($duration > $threshold)
                $handler($this->connection(), $committed, $duration);
    }
}
