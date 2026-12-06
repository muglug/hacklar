namespace Illuminate\Database;
final class Connection
    implements \Lara\SavepointExecutor, \Lara\TransactionAwareExecutor {
    private \Lara\SerialQueue $queue;
    private ?Awaitable<void> $closing = null;
    private bool $broken = false;
    public function __construct(private \Lara\Driver $driver) {
        $this->queue = new \Lara\SerialQueue();
    }
    public function dialect(): \Lara\Dialect {
        return $this->driver->dialect();
    }

    public function owns(\Lara\Transaction $tx): bool {
        return $tx->usesDriver($this->driver);
    }

    public function currentTransaction(): ?\Lara\Transaction {
        $scope = \Lara\ConnectionContext::current($this->driver);
        return $scope is \Lara\Transaction ? $scope : null;
    }

    private function schedule<T>(
        (function(): Awaitable<T>) $work,
    ): Awaitable<T> {
        invariant($this->closing is null, 'Database is closing');
        return $this->queue->run(async () ==> {
            invariant(
                !$this->broken,
                'Connection is unusable after failed rollback',
            );
            return await $work();
        });
    }

    public function execute(\Lara\Sql $sql): Awaitable<\Lara\QueryResult> {
        $scope = \Lara\ConnectionContext::current($this->driver);
        if ($scope is nonnull) return $scope->execute($sql);
        return $this->schedule(() ==> $this->driver->execute($sql));
    }

    private static async function scoped<TScope as \Lara\ConnectionScope, T>(
        TScope $scope,
        (function(TScope): Awaitable<T>) $callback,
    ): Awaitable<T> {
        try {
            $value = await $callback($scope);
        } finally {
            $failure = await $scope->finish();
        }
        if ($failure is nonnull) throw $failure;
        return $value;
    }

    public function withConnection<T>(
        (function(\Lara\ConnectionScope): Awaitable<T>) $callback,
    ): Awaitable<T> {
        $current = \Lara\ConnectionContext::current($this->driver);
        if ($current is nonnull) return $callback($current);
        return $this->schedule(() ==> {
            $scope = new \Lara\ConnectionScope($this->driver);
            return \Lara\ConnectionContext::using(
                $this->driver,
                $scope,
                () ==> self::scoped($scope, $callback),
            );
        });
    }

    public function withSavepointIfNeeded<T>(
        (function(): Awaitable<T>) $work,
    ): Awaitable<T> {
        $current = $this->currentTransaction();
        return $current is nonnull
            ? $current->withSavepointIfNeeded($work)
            : $work();
    }

    public async function transaction<T>(
        (function(\Lara\Transaction): Awaitable<T>) $callback,
        int $attempts = 1,
        bool $immediate = false,
    ): Awaitable<T> {
        invariant($attempts > 0, 'Transaction attempts must be positive');
        invariant(
            !$immediate || $this->dialect() === \Lara\Dialect::SQLITE,
            'BEGIN IMMEDIATE needs SQLite',
        );
        $current = $this->currentTransaction();
        if ($current is nonnull) return await $current->savepoint($callback);
        $result = await $this->schedule(async () ==> {
            for ($attempt = 1; ; $attempt++) {
                $tx = new \Lara\Transaction($this->driver);
                await $this->driver->execute(
                    $immediate
                        ? \Lara\Sql::raw('BEGIN IMMEDIATE')
                        : \Lara\Sql::raw('BEGIN'),
                );
                try {
                    $value = await \Lara\ConnectionContext::using(
                        $this->driver,
                        $tx,
                        () ==> self::scoped($tx, $callback),
                    );
                    await $this->driver->execute(\Lara\Sql::raw('COMMIT'));
                    return tuple($value, $tx);
                } catch (\Throwable $error) {
                    try {
                        await $this->driver
                            ->execute(\Lara\Sql::raw('ROLLBACK'));
                    } catch (\Throwable $rollback) {
                        $this->broken = true;
                        throw $rollback;
                    }
                    if (
                        $attempt >= $attempts || !self::concurrencyError($error)
                    )
                        throw $error;
                }
            }
        });
        // Release the connection before callbacks run, so a handler may start a
        // transaction of its own. A callback failure cannot roll back a commit.
        list($value, $committed) = $result;
        foreach ($committed->committedActions() as $action)
            await $action();
        return $value;
    }

    private static function concurrencyError(\Throwable $error): bool {
        $message = \HH\Lib\Str\lowercase($error->getMessage());
        return \HH\Lib\C\any(
            vec[
                'deadlock',
                'database is locked',
                'database table is locked',
                'lock wait timeout exceeded',
            ],
            $text ==> \HH\Lib\Str\contains($message, $text),
        );
    }

    public function close(): Awaitable<void> {
        $this->closing ??= $this->queue->run(() ==> $this->driver->close());
        return $this->closing;
    }
}
