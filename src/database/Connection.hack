namespace Lara;

interface Driver extends Executor {
  public function close(): Awaitable<void>;
}

final class MysqlDriver implements Driver {
  private function __construct(private \AsyncMysqlConnection $connection) {}

  public static async function connect(
    string $host,
    int $port,
    string $database,
    string $user,
    string $password,
  ): Awaitable<Database> {
    $pool = new \AsyncMysqlConnectionPool(dict[]);
    $connection = await $pool->connect($host, $port, $database, $user, $password);
    return new Database(new MysqlDriver($connection));
  }

  public function dialect(): Dialect {
    return Dialect::MYSQL;
  }

  public async function execute(Sql $sql): Awaitable<QueryResult> {
    $result = await $this->connection->queryAsync($sql->mysql());
    return shape('rows' => $result->dictRowsTyped(), 'affected' => $result->numRowsAffected());
  }

  public async function close(): Awaitable<void> {
    $this->connection->close();
  }
}

// Each action waits for its predecessor, including a failed one.
final class SerialQueue {
  private ?Awaitable<void> $tail = null;

  private static async function settle<T>(Awaitable<T> $work): Awaitable<void> {
    try {
      await $work;
    } catch (\Throwable $_) {
    }
  }

  private static async function after<T>(
    ?Awaitable<void> $previous,
    (function(): Awaitable<T>) $work,
  ): Awaitable<T> {
    await \HH\RescheduleWaitHandle::create(\HH\RescheduleWaitHandle::QUEUE_DEFAULT, 0);
    if ($previous is nonnull) await $previous;
    return await $work();
  }

  public function run<T>((function(): Awaitable<T>) $work): Awaitable<T> {
    $next = self::after($this->tail, $work);
    $this->tail = self::settle($next);
    return $next;
  }
}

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

final class Transaction extends ConnectionScope {}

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
    return $this->schedule(() ==> self::scoped(new ConnectionScope($this->driver), $callback));
  }

  public function transaction<T>(
    (function(Transaction): Awaitable<T>) $callback,
    bool $immediate = false,
  ): Awaitable<T> {
    invariant(!$immediate || $this->dialect() === Dialect::SQLITE, 'BEGIN IMMEDIATE needs SQLite');
    return $this->schedule(async () ==> {
      await $this->driver->execute($immediate ? Sql::raw('BEGIN IMMEDIATE') : Sql::raw('BEGIN'));
      try {
        $value = await self::scoped(new Transaction($this->driver), $callback);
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
  }

  public function close(): Awaitable<void> {
    $this->closing ??= $this->queue->run(() ==> $this->driver->close());
    return $this->closing;
  }
}
