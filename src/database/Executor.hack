namespace Lara;

interface Executor {
  public function dialect(): Dialect;
  public function execute(Sql $sql): Awaitable<QueryResult>;
}
