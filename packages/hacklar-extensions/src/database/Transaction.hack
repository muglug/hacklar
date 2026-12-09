namespace Hacklar;

type PendingTransactionValue = shape(
    'value' => nonnull,
    'publish' => (function(): Awaitable<void>),
);

final class Transaction
    extends \Hacklar\ConnectionScope
    implements \Hacklar\SavepointExecutor, \Hacklar\TransactionAwareExecutor {
    private vec<(function(): Awaitable<void>)> $onCommit = vec[];
    private ?Transaction $parentSavepoint = null;
    private dict<string, PendingTransactionValue> $pendingValues = dict[];
    private bool $testBaseline = false;

    public function usesDriver(\Hacklar\Driver $driver): bool {
        return \spl_object_hash($this->driver) === \spl_object_hash($driver);
    }

    // 1 for the outer transaction, plus one per enclosing savepoint.
    public function level(): int {
        $level = 1;
        $parent = $this->parentSavepoint;
        while ($parent is nonnull) {
            $level++;
            $parent = $parent->parentSavepoint;
        }
        return $level;
    }

    public function currentTransaction(): ?Transaction {
        return $this->active ? ($this->activeDescendant() ?? $this) : null;
    }

    <<__Override>>
    public function execute(
        \Hacklar\Sql $sql,
        bool $observe = true,
    ): Awaitable<\HackCompat\QueryResult> {
        $descendant = $this->activeDescendant();
        if ($descendant is null) return parent::execute($sql, $observe);
        invariant($this->active, 'Transaction has finished');
        return $descendant->execute($sql, $observe);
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

    // Laravel's testing DatabaseTransactionsManager treats the test's own
    // transaction as the baseline: work committed by a transaction opened
    // inside it runs its after-commit callbacks at once, as it would
    // outside the test.
    public function treatAsTestBaseline(): void {
        $this->testBaseline = true;
    }

    public function isTestBaseline(): bool {
        return $this->testBaseline;
    }

    public async function savepoint<T>(
        (function(\Hacklar\Transaction): Awaitable<T>) $work,
    ): Awaitable<T> {
        invariant($this->active, 'Transaction has finished');
        $descendant = $this->activeDescendant();
        if ($descendant is nonnull) return await $descendant->savepoint($work);
        list($result, $committed) = await $this->queue->run(async () ==> {
            $name = \Hacklar\Sql::identifier(
                'sp_'.\bin2hex(\HH\Lib\SecureRandom\string(12)),
            );
            $release = \Hacklar\Sql::raw('RELEASE SAVEPOINT ')->then($name);
            await $this->driver
                ->execute(\Hacklar\Sql::raw('SAVEPOINT ')->then($name));
            $inner = new \Hacklar\Transaction($this->driver);
            $inner->parentSavepoint = $this;
            $inner->errorMapper = $this->errorMapper;
            $inner->executed = $this->executed;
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
            foreach ($inner->pendingValues as $key => $pending)
                $this->pendingValues[$key] = $pending;
            if ($this->testBaseline)
                return tuple($result, $inner->onCommit);
            foreach ($inner->onCommit as $callback)
                $this->onCommit[] = $callback;
            return tuple($result, vec[]);
        });
        foreach ($committed as $callback)
            await $callback();
        return $result;
    }

    // The number of after-commit callbacks registered so far, so a manual
    // savepoint rollback can discard the ones registered after it.
    public function afterCommitMark(): int {
        return \HH\Lib\C\count($this->onCommit);
    }

    public function discardAfterCommitSince(int $mark): void {
        $this->onCommit = \HH\Lib\Vec\take($this->onCommit, $mark);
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

    public function stageValue(
        string $key,
        nonnull $value,
        (function(): Awaitable<void>) $publish,
    ): void {
        invariant($this->active, 'Transaction has finished');
        $descendant = $this->activeDescendant();
        if ($descendant is nonnull) {
            $descendant->stageValue($key, $value, $publish);
            return;
        }
        $this->pendingValues[$key] =
            shape('value' => $value, 'publish' => $publish);
    }

    public function stagedValue<<<__Enforceable>> reify T as nonnull>(
        string $key,
    ): ?T {
        invariant($this->active, 'Transaction has finished');
        $scope = $this->activeDescendant() ?? $this;
        $pending = $scope->findStagedValue($key);
        return $pending is nonnull ? $pending['value'] as T : null;
    }

    private function findStagedValue(string $key): ?PendingTransactionValue {
        return $this->pendingValues[$key] ??
            $this->parentSavepoint?->findStagedValue($key);
    }

    public function committedActions(): vec<(function(): Awaitable<void>)> {
        // Publish the final values before running external commit callbacks.
        $publish = vec[];
        foreach ($this->pendingValues as $pending)
            $publish[] = $pending['publish'];
        return \HH\Lib\Vec\concat($publish, $this->onCommit);
    }

    // As in Laravel, only an exception escaping the transaction callback
    // rolls back the transaction. Applications may catch statement/hook errors.
    public async function guard<T>(
        (function(\Hacklar\Transaction): Awaitable<T>) $action,
    ): Awaitable<T> {
        return await $action($this);
    }
}
