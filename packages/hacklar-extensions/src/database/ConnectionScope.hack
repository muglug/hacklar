namespace Hacklar;
<<__Sealed(\Hacklar\Transaction::class)>>
class ConnectionScope implements \Hacklar\Executor {
    protected bool $active = true;
    protected ?\Throwable $failure = null;
    protected \Hacklar\SerialQueue $queue;
    // Turns a driver error into the connection's exception, as
    // Illuminate\Database\Connection maps errors to QueryException.
    protected ?(function(\Hacklar\Sql, \Throwable): \Throwable) $errorMapper =
        null;
    public function __construct(protected \Hacklar\Driver $driver) {
        $this->queue = new \Hacklar\SerialQueue();
    }

    // Runs after each statement with its elapsed milliseconds, as
    // Illuminate\Database\Connection logs a query and fires QueryExecuted.
    protected ?(function(\Hacklar\Sql, float): Awaitable<void>) $executed =
        null;

    public function onExecuted(
        ?(function(\Hacklar\Sql, float): Awaitable<void>) $callback,
    ): void {
        $this->executed = $callback;
    }

    public function mapErrorsWith(
        ?(function(\Hacklar\Sql, \Throwable): \Throwable) $mapper,
    ): this {
        $this->errorMapper = $mapper;
        return $this;
    }
    public function dialect(): \Hacklar\Dialect {
        return $this->driver->dialect();
    }

    // $observe false skips the onExecuted callback, for a connection that
    // logs the statement itself.
    public function execute(
        \Hacklar\Sql $sql,
        bool $observe = true,
    ): Awaitable<\HackCompat\QueryResult> {
        invariant($this->active, 'Connection scope has finished');
        return $this->observed($sql, $observe);
    }

    private async function observed(
        \Hacklar\Sql $sql,
        bool $observe,
    ): Awaitable<\HackCompat\QueryResult> {
        $started = (float)\microtime(true);
        $result = await $this->runStatement($sql);
        $executed = $observe ? $this->executed : null;
        // Outside the queue, so a listener's own queries can join the scope.
        if ($executed is nonnull)
            await $executed(
                $sql,
                \HH\Lib\Math\round(
                    ((float)\microtime(true) - $started) * 1000.0,
                    2,
                ),
            );
        return $result;
    }

    private function runStatement(
        \Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult> {
        return $this->queue->run(async () ==> {
            try {
                $driver = $this->driver;
                if (
                    $this is \Hacklar\Transaction &&
                    $driver is \HackCompat\Database\SQLiteDriver
                ) {
                    return await $driver->execute($sql, true);
                }
                return await $driver->execute($sql);
            } catch (\Throwable $error) {
                $mapper = $this->errorMapper;
                throw $mapper is null ? $error : $mapper($sql, $error);
            }
        });
    }

    public async function finish(): Awaitable<?\Throwable> {
        $this->active = false;
        await $this->queue->run(async () ==> {});
        return $this->failure;
    }
}
