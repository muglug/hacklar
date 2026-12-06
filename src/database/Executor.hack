namespace Lara;

interface Executor {
  public function dialect(): Dialect;
  public function execute(Sql $sql): Awaitable<QueryResult>;
}

interface ReadExecutor extends Executor {
  public function select(Sql $sql): Awaitable<QueryResult>;
}
