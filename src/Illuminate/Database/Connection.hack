namespace Illuminate\Database;
final class Connection
    implements \Hacklar\SavepointExecutor, \Hacklar\TransactionAwareExecutor {
    private \Hacklar\SerialQueue $queue;
    private ?Awaitable<void> $closing = null;
    private bool $broken = false;
    public function __construct(private \Hacklar\Driver $driver) {
        $this->queue = new \Hacklar\SerialQueue();
    }
    public function dialect(): \Hacklar\Dialect {
        return $this->driver->dialect();
    }

    public function owns(\Hacklar\Transaction $tx): bool {
        return $tx->usesDriver($this->driver);
    }

    public function currentTransaction(): ?\Hacklar\Transaction {
        $scope = \Hacklar\ConnectionContext::current($this->driver);
        return $scope is \Hacklar\Transaction ? $scope : null;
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

    public function execute(
        \Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult> {
        $scope = \Hacklar\ConnectionContext::current($this->driver);
        if ($scope is nonnull) return $scope->execute($sql);
        return $this->schedule(() ==> $this->driver->execute($sql));
    }

    private static async function scoped<TScope as \Hacklar\ConnectionScope, T>(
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
        (function(\Hacklar\ConnectionScope): Awaitable<T>) $callback,
    ): Awaitable<T> {
        $current = \Hacklar\ConnectionContext::current($this->driver);
        if ($current is nonnull) return $callback($current);
        return $this->schedule(() ==> {
            $scope = new \Hacklar\ConnectionScope($this->driver);
            return \Hacklar\ConnectionContext::using(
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
        (function(\Hacklar\Transaction): Awaitable<T>) $callback,
        int $attempts = 1,
        bool $immediate = false,
    ): Awaitable<T> {
        invariant($attempts > 0, 'Transaction attempts must be positive');
        invariant(
            !$immediate || $this->dialect() === \Hacklar\Dialect::SQLITE,
            'BEGIN IMMEDIATE needs SQLite',
        );
        $current = $this->currentTransaction();
        if ($current is nonnull) return await $current->savepoint($callback);
        $result = await $this->schedule(async () ==> {
            for ($attempt = 1; ; $attempt++) {
                $tx = new \Hacklar\Transaction($this->driver);
                await $this->driver->execute(
                    $immediate
                        ? \Hacklar\Sql::raw('BEGIN IMMEDIATE')
                        : \Hacklar\Sql::raw('BEGIN'),
                );
                try {
                    $value = await \Hacklar\ConnectionContext::using(
                        $this->driver,
                        $tx,
                        () ==> self::scoped($tx, $callback),
                    );
                    await $this->driver->execute(\Hacklar\Sql::raw('COMMIT'));
                    return tuple($value, $tx);
                } catch (\Throwable $error) {
                    try {
                        await $this->driver
                            ->execute(\Hacklar\Sql::raw('ROLLBACK'));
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
