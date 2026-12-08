namespace Hacklar;

interface TransactionAwareExecutor extends Executor {
    public function currentTransaction(): ?Transaction;
}
