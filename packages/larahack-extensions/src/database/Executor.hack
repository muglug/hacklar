namespace Lara;
interface Executor {
    public function dialect(): \Lara\Dialect;
    public function execute(\Lara\Sql $sql): Awaitable<\Lara\QueryResult>;
}

interface ReadExecutor extends \Lara\Executor {
    public function select(\Lara\Sql $sql): Awaitable<\Lara\QueryResult>;
}

interface TransactionAwareExecutor extends Executor {
    public function currentTransaction(): ?Transaction;
}

interface SavepointExecutor extends Executor {
    public function withSavepointIfNeeded<T>(
        (function(): Awaitable<T>) $work,
    ): Awaitable<T>;
}
