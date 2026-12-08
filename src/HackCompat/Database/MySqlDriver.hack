namespace HackCompat\Database;

// The MySQL driver under Illuminate\Database\MySqlConnection: HHVM's async
// MySQL client. Connectors\MySqlConnector opens it.
final class MySqlDriver implements \Hacklar\Driver {
    public function __construct(private \AsyncMysqlConnection $connection) {}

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
