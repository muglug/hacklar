namespace Hacklar;
<<__Sealed(\Hacklar\Transaction::class)>>
class ConnectionScope implements \Hacklar\Executor {
    protected bool $active = true;
    protected ?\Throwable $failure = null;
    protected \Hacklar\SerialQueue $queue;
    public function __construct(protected \Hacklar\Driver $driver) {
        $this->queue = new \Hacklar\SerialQueue();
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
                    $driver is \Illuminate\Database\Connectors\SQLiteConnector
                ) {
                    return await $driver->execute($sql, true);
                }
                return await $driver->execute($sql);
            } catch (\Throwable $error) {
                throw $error;
            }
        });
    }

    public async function finish(): Awaitable<?\Throwable> {
        $this->active = false;
        await $this->queue->run(async () ==> {});
        return $this->failure;
    }
}
