namespace Lara;

use namespace HH\Lib\{C, Str};

final class TracedExecutor implements ReadExecutor {
  private function __construct(private Executor $db, private Span $parent) {}

  public static function wrap(Executor $db, ?Span $span): Executor {
    return $span is null ? $db : new TracedExecutor($db, $span);
  }

  public function dialect(): Dialect {
    return $this->db->dialect();
  }

  private async function query(Sql $sql, bool $read): Awaitable<QueryResult> {
    $verb = Str\uppercase(Str\split(Str\trim_left($sql->text()), ' ', 2)[0]);
    if (
      !C\contains(
        keyset[
          'SELECT',
          'UPDATE',
          'DELETE',
          'INSERT',
          'CREATE',
          'DROP',
          'ALTER',
        ],
        $verb,
      )
    ) $verb = 'SQL';
    $span = $this->parent->child($verb, 3);
    $success = false;
    try {
      $work = $read
        ? ReadWriteConnection::read($this->db, $sql)
        : $this->db->execute($sql);
      $result = await $work;
      $success = true;
      return $result;
    } finally {
      $span->finish(
        dict[
          'db.system.name' => (string)$this->db->dialect(),
          'db.operation.name' => $verb,
        ],
        !$success,
      );
    }
  }
  public function execute(Sql $sql): Awaitable<QueryResult> {
    return $this->query($sql, false);
  }
  public function select(Sql $sql): Awaitable<QueryResult> {
    return $this->query($sql, true);
  }
}
