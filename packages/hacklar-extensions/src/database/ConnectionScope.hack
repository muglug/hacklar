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

    public function mapErrorsWith(
        ?(function(\Hacklar\Sql, \Throwable): \Throwable) $mapper,
    ): this {
        $this->errorMapper = $mapper;
        return $this;
    }
    public function dialect(): \Hacklar\Dialect {
        return $this->driver->dialect();
    }

    public function execute(
        \Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult> {
        invariant($this->active, 'Connection scope has finished');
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
