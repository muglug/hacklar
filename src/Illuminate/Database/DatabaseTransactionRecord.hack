namespace Illuminate\Database;

type TransactionCallback = (function(): Awaitable<void>);

/**
 * Laravel's DatabaseTransactionRecord: one transaction level on a named
 * connection, with the callbacks to run when it commits or rolls back.
 * Callbacks are async, as connection work is.
 */
final class DatabaseTransactionRecord {
    protected vec<TransactionCallback> $callbacks = vec[];
    protected vec<TransactionCallback> $callbacksForRollback = vec[];

    public function __construct(
        public string $connection,
        public int $level,
        public ?DatabaseTransactionRecord $parent = null,
    ) {}

    public function addCallback(TransactionCallback $callback): void {
        $this->callbacks[] = $callback;
    }

    public function addCallbackForRollback(
        TransactionCallback $callback,
    ): void {
        $this->callbacksForRollback[] = $callback;
    }

    public async function executeCallbacks(): Awaitable<void> {
        foreach ($this->callbacks as $callback)
            await $callback();
    }

    public async function executeCallbacksForRollback(): Awaitable<void> {
        foreach ($this->callbacksForRollback as $callback)
            await $callback();
    }

    public function getCallbacks(): vec<TransactionCallback> {
        return $this->callbacks;
    }

    public function getCallbacksForRollback(): vec<TransactionCallback> {
        return $this->callbacksForRollback;
    }
}
