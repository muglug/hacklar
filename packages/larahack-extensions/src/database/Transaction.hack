namespace Lara;
final class Transaction extends \Lara\ConnectionScope {
    private vec<(function(): Awaitable<void>)> $onCommit = vec[];

    public function usesDriver(\Lara\Driver $driver): bool {
        return \spl_object_hash($this->driver) === \spl_object_hash($driver);
    }

    public function savepoint<T>(
        (function(\Lara\Transaction): Awaitable<T>) $work,
    ): Awaitable<T> {
        invariant($this->active, 'Transaction has finished');
        return $this->queue->run(async () ==> {
            $name = \Lara\Sql::identifier(
                'sp_'.\bin2hex(\HH\Lib\SecureRandom\string(12)),
            );
            $release = \Lara\Sql::raw('RELEASE SAVEPOINT ')->then($name);
            await $this->driver
                ->execute(\Lara\Sql::raw('SAVEPOINT ')->then($name));
            $inner = new \Lara\Transaction($this->driver);
            try {
                try {
                    $result = await \Lara\ConnectionContext::using(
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
                            \Lara\Sql::raw('ROLLBACK TO SAVEPOINT ')->then(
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
        $this->onCommit[] = $action;
    }

    public function committedActions(): vec<(function(): Awaitable<void>)> {
        return $this->onCommit;
    }

    // As in Laravel, only an exception escaping the transaction callback
    // rolls back the transaction. Applications may catch statement/hook errors.
    public async function guard<T>(
        (function(\Lara\Transaction): Awaitable<T>) $action,
    ): Awaitable<T> {
        return await $action($this);
    }
}
