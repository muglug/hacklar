namespace Lara;
<<__Sealed(\Lara\Transaction::class)>>
class ConnectionScope implements \Lara\Executor {
    protected bool $active = true;
    protected ?\Throwable $failure = null;
    protected \Lara\SerialQueue $queue;
    public function __construct(protected \Lara\Driver $driver) {
        $this->queue = new \Lara\SerialQueue();
    }
    public function dialect(): \Lara\Dialect {
        return $this->driver->dialect();
    }

    public function execute(\Lara\Sql $sql): Awaitable<\Lara\QueryResult> {
        invariant($this->active, 'Connection scope has finished');
        return $this->queue->run(async () ==> {
            try {
                $driver = $this->driver;
                if (
                    $this is \Lara\Transaction &&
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
