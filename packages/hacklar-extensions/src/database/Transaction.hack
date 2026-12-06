namespace Hacklar;
final class Transaction
    extends \Hacklar\ConnectionScope
    implements \Hacklar\SavepointExecutor, \Hacklar\TransactionAwareExecutor {
    private vec<(function(): Awaitable<void>)> $onCommit = vec[];
    private ?Transaction $parentSavepoint = null;

    public function usesDriver(\Hacklar\Driver $driver): bool {
        return \spl_object_hash($this->driver) === \spl_object_hash($driver);
    }

    public function currentTransaction(): ?Transaction {
        return $this->active ? ($this->activeDescendant() ?? $this) : null;
    }

    <<__Override>>
    public function execute(
        \Hacklar\Sql $sql,
    ): Awaitable<\Hacklar\QueryResult> {
        $descendant = $this->activeDescendant();
        if ($descendant is null) return parent::execute($sql);
        invariant($this->active, 'Transaction has finished');
        return $descendant->execute($sql);
    }

    public function withSavepointIfNeeded<T>(
        (function(): Awaitable<T>) $work,
    ): Awaitable<T> {
        return $this->savepoint($_ ==> $work());
    }

    // Only an ancestor in the current async scope can join the inner queue.
    private function activeDescendant(): ?Transaction {
        $current = \Hacklar\ConnectionContext::current($this->driver);
        if (!($current is Transaction)) return null;
        $parent = $current->parentSavepoint;
        while ($parent is nonnull) {
            if (\spl_object_hash($parent) === \spl_object_hash($this))
                return $current;
            $parent = $parent->parentSavepoint;
        }
        return null;
    }

    public function savepoint<T>(
        (function(\Hacklar\Transaction): Awaitable<T>) $work,
    ): Awaitable<T> {
        invariant($this->active, 'Transaction has finished');
        $descendant = $this->activeDescendant();
        if ($descendant is nonnull) return $descendant->savepoint($work);
        return $this->queue->run(async () ==> {
            $name = \Hacklar\Sql::identifier(
                'sp_'.\bin2hex(\HH\Lib\SecureRandom\string(12)),
            );
            $release = \Hacklar\Sql::raw('RELEASE SAVEPOINT ')->then($name);
            await $this->driver
                ->execute(\Hacklar\Sql::raw('SAVEPOINT ')->then($name));
            $inner = new \Hacklar\Transaction($this->driver);
            $inner->parentSavepoint = $this;
            try {
                try {
                    $result = await \Hacklar\ConnectionContext::using(
                        $this->driver,
                        $inner,
                        () ==> $work($inner),
                    );
                } finally {
                    $error = await $inner->finish();
                }
                if ($error is nonnull) throw $error;
                await $this->driver->execute($release);
            } catch (\Throwable $failure) {
                try {
                    await $this->driver
                        ->execute(
                            \Hacklar\Sql::raw('ROLLBACK TO SAVEPOINT ')->then(
                                $name,
                            ),
                        );
                    await $this->driver->execute($release);
                } catch (\Throwable $rollback) {
                    $this->failure ??= $rollback;
                    throw $rollback;
                }
                throw $failure;
            }
            foreach ($inner->committedActions() as $callback)
                $this->onCommit[] = $callback;
            return $result;
        });
    }

    public function afterCommit((function(): Awaitable<void>) $action): void {
        invariant($this->active, 'Transaction has finished');
        $descendant = $this->activeDescendant();
        if ($descendant is nonnull) {
            $descendant->afterCommit($action);
            return;
        }
        $this->onCommit[] = $action;
    }

    public function committedActions(): vec<(function(): Awaitable<void>)> {
        return $this->onCommit;
    }

    // As in Laravel, only an exception escaping the transaction callback
    // rolls back the transaction. Applications may catch statement/hook errors.
    public async function guard<T>(
        (function(\Hacklar\Transaction): Awaitable<T>) $action,
    ): Awaitable<T> {
        return await $action($this);
    }
}
