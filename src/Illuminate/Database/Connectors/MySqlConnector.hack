namespace Illuminate\Database\Connectors;
final class MySqlConnector implements \Lara\Driver {
    private function __construct(private \AsyncMysqlConnection $connection) {}

    public static async function connect(
        string $host,
        int $port,
        string $database,
        string $user,
        string $password,
    ): Awaitable<\Illuminate\Database\Connection> {
        $connection = await \AsyncMysqlClient::connect(
            $host,
            $port,
            $database,
            $user,
            $password,
        );
        return new \Illuminate\Database\Connection(
            new \Illuminate\Database\Connectors\MySqlConnector($connection),
        );
    }

    public function dialect(): \Lara\Dialect {
        return \Lara\Dialect::MYSQL;
    }

    public async function execute(
        \Lara\Sql $sql,
    ): Awaitable<\Lara\QueryResult> {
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
