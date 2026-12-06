namespace Lara;

final class Database implements Executor {
  private SerialQueue $queue;
  private ?Awaitable<void> $closing = null;
  private bool $broken = false;
  public function __construct(private Driver $driver) {
    $this->queue = new SerialQueue();
  }
  public function dialect(): Dialect {
    return $this->driver->dialect();
  }

  public function owns(Transaction $tx): bool {
    return $tx->usesDriver($this->driver);
  }

  private function schedule<T>((function(): Awaitable<T>) $work): Awaitable<T> {
    invariant($this->closing is null, 'Database is closing');
    return $this->queue->run(async () ==> {
      invariant(!$this->broken, 'Connection is unusable after failed rollback');
      return await $work();
    });
  }

  public function execute(Sql $sql): Awaitable<QueryResult> {
    return $this->schedule(() ==> $this->driver->execute($sql));
  }

  private static async function scoped<TScope as ConnectionScope, T>(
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
    (function(ConnectionScope): Awaitable<T>) $callback,
  ): Awaitable<T> {
    return $this->schedule(
      () ==> self::scoped(new ConnectionScope($this->driver), $callback),
    );
  }

  public async function transaction<T>(
    (function(Transaction): Awaitable<T>) $callback,
    bool $immediate = false,
  ): Awaitable<T> {
    invariant(
      !$immediate || $this->dialect() === Dialect::SQLITE,
      'BEGIN IMMEDIATE needs SQLite',
    );
    $tx = new Transaction($this->driver);
    $result = await $this->schedule(async () ==> {
      await $this->driver
        ->execute($immediate ? Sql::raw('BEGIN IMMEDIATE') : Sql::raw('BEGIN'));
      try {
        $value = await self::scoped($tx, $callback);
        await $this->driver->execute(Sql::raw('COMMIT'));
        return $value;
      } catch (\Throwable $error) {
        try {
          await $this->driver->execute(Sql::raw('ROLLBACK'));
        } catch (\Throwable $rollback) {
          $this->broken = true;
          throw $rollback;
        }
        throw $error;
      }
    });
    // Release the connection before callbacks run, so a handler may start a
    // transaction of its own. A callback failure cannot roll back a commit.
    $failure = null;
    foreach ($tx->committedActions() as $action) {
      try {
        await $action();
      } catch (\Throwable $error) {
        $failure ??= $error;
      }
    }
    if ($failure is nonnull) throw $failure;
    return $result;
  }

  public function close(): Awaitable<void> {
    $this->closing ??= $this->queue->run(() ==> $this->driver->close());
    return $this->closing;
  }
}
