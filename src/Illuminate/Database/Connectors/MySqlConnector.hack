namespace Illuminate\Database\Connectors;
final class MySqlConnector implements \Hacklar\Driver {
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

    public function dialect(): \Hacklar\Dialect {
        return \Hacklar\Dialect::MYSQL;
    }

    public async function execute(
        \Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult> {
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
