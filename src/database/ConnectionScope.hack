namespace Lara;

<<__Sealed(Transaction::class)>>
class ConnectionScope implements Executor {
  private bool $active = true;
  private ?\Throwable $failure = null;
  private SerialQueue $queue;
  public function __construct(private Driver $driver) {
    $this->queue = new SerialQueue();
  }
  public function dialect(): Dialect {
    return $this->driver->dialect();
  }

  public function execute(Sql $sql): Awaitable<QueryResult> {
    invariant($this->active, 'Connection scope has finished');
    return $this->queue->run(async () ==> {
      try {
        $driver = $this->driver;
        if ($this is Transaction && $driver is SqliteDriver) {
          return await $driver->execute($sql, true);
        }
        return await $driver->execute($sql);
      } catch (\Throwable $error) {
        $this->failure ??= $error;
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
