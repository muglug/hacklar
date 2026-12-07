namespace Hacklar;
interface Executor {
    public function dialect(): \Hacklar\Dialect;
    public function execute(
        \Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult>;
}

interface ReadExecutor extends \Hacklar\Executor {
    public function select(
        \Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult>;
}

interface TransactionAwareExecutor extends Executor {
    public function currentTransaction(): ?Transaction;
}

interface SavepointExecutor extends Executor {
    public function withSavepointIfNeeded<T>(
        (function(): Awaitable<T>) $work,
    ): Awaitable<T>;
}
