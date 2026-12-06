namespace Lara;

final class MysqlDriver implements Driver {
  private function __construct(private \AsyncMysqlConnection $connection) {}

  public static async function connect(
    string $host,
    int $port,
    string $database,
    string $user,
    string $password,
  ): Awaitable<Database> {
    $connection = await \AsyncMysqlClient::connect(
      $host,
      $port,
      $database,
      $user,
      $password,
    );
    return new Database(new MysqlDriver($connection));
  }

  public function dialect(): Dialect {
    return Dialect::MYSQL;
  }

  public async function execute(Sql $sql): Awaitable<QueryResult> {
    $result = await $this->connection->queryAsync($sql->mysql());
    return shape(
      'rows' => $result->dictRowsTyped(),
      'affected' => $result->numRowsAffected(),
    );
  }

  public async function close(): Awaitable<void> {
    $this->connection->close();
  }
}
