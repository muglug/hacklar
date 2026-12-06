namespace Lara;

use namespace HH\Lib\C;

final class Connections {
  private dict<string, ReadWriteConnection> $connections = dict[];
  public function add(
    string $name,
    Database $writer,
    ?Database $reader,
    bool $sticky = true,
  ): void {
    invariant(
      $name !== '' && !C\contains_key($this->connections, $name),
      'Duplicate or empty connection name',
    );
    invariant(
      $reader is null || $reader->dialect() === $writer->dialect(),
      'Database engines must match',
    );
    $this->connections[$name] =
      new ReadWriteConnection($writer, $reader, $sticky);
  }
  public function get(string $name): ReadWriteConnection {
    $connection = $this->connections[$name] ?? null;
    if ($connection is null)
      throw
        new \InvalidArgumentException('Unknown database connection: '.$name);
    return $connection;
  }
}

// Raw execute() is always sent to the primary. Builders identify SELECTs at the
// point of construction, including reads that use CTEs or provider functions.
final class ReadWriteConnection implements ReadExecutor {
  private bool $wrote = false;
  public function __construct(
    private Database $writer,
    private ?Database $reader,
    private bool $sticky,
  ) {}
  public function dialect(): Dialect {
    return $this->writer->dialect();
  }
  public function execute(Sql $sql): Awaitable<QueryResult> {
    $this->wrote = true;
    return $this->writer->execute($sql);
  }
  public function select(Sql $sql): Awaitable<QueryResult> {
    $reader = $this->sticky && $this->wrote
      ? $this->writer
      : ($this->reader ?? $this->writer);
    return $reader->execute($sql);
  }
  public function transaction<T>(
    (function(Transaction): Awaitable<T>) $work,
    bool $immediate = false,
  ): Awaitable<T> {
    $this->wrote = true;
    return $this->writer->transaction($work, $immediate);
  }
  public static function read(Executor $db, Sql $sql): Awaitable<QueryResult> {
    return $db is ReadExecutor ? $db->select($sql) : $db->execute($sql);
  }
}
