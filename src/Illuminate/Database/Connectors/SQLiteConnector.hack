namespace Illuminate\Database\Connectors;
final class SQLiteConnector implements \Hacklar\Driver {
    private function __construct(private ?\PDO $connection) {}

    // The optional executable argument is retained for existing callers.
    // With a dispatcher, the connection uses it and fires Laravel's
    // ConnectionEstablished once the database is open.
    public static async function connect(
        string $path,
        string $_hhvm = 'hhvm',
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?\Illuminate\Events\Dispatcher<
            \Illuminate\Database\ConnectionDispatchedEvent,
        > $events = null,
    ): Awaitable<\Illuminate\Database\Connection> {
        $pdo = new \PDO('sqlite:'.$path);
        $pdo->setAttribute(\PDO::ATTR_ERRMODE, \PDO::ERRMODE_EXCEPTION);
        $pdo->setAttribute(\PDO::ATTR_TIMEOUT, 0);
        $db = new \Illuminate\Database\Connection(
            new \Illuminate\Database\Connectors\SQLiteConnector($pdo),
        );
        await $db->execute(\Hacklar\Sql::raw('PRAGMA foreign_keys = ON'));
        if ($events is nonnull) {
            $db->setEventDispatcher($events);
            await $events->dispatch(
                new \Illuminate\Database\Events\ConnectionEstablished($db),
            );
        }
        return $db;
    }

    public function dialect(): \Hacklar\Dialect {
        return \Hacklar\Dialect::SQLITE;
    }

    private static function startStatement(
        \PDO $pdo,
        \Hacklar\Sql $sql,
    ): \PDOStatement {
        $stmt = $pdo->prepare($sql->text()) as \PDOStatement;
        foreach ($sql->bindings() as $index => $value) {
            // HHVM's SQLite PDO binds PARAM_INT as a 32-bit integer, so a
            // wider int is bound as its decimal string, which an INTEGER
            // column's affinity turns back into the same integer.
            if ($value is int && ($value > 2147483647 || $value < -2147483648))
                $value = (string)$value;
            $type = $value is null
                ? \PDO::PARAM_NULL
                : ($value is int ? \PDO::PARAM_INT : \PDO::PARAM_STR);
            $stmt->bindValue($index + 1, $value, $type);
        }
        $stmt->execute();
        return $stmt;
    }

    public async function execute(
        \Hacklar\Sql $sql,
        bool $inside_transaction = false,
    ): Awaitable<\HackCompat\QueryResult> {
        $pdo = $this->connection;
        invariant($pdo is nonnull, 'SQLite connection is closed');
        // A competing transaction may need this request's scheduler to release its lock.
        // SQLite permits retrying the initial step in autocommit mode and COMMIT.
        // A busy statement inside a managed transaction must instead roll it back.
        $deadline = \clock_gettime_ns(\CLOCK_MONOTONIC) + 60000000000;
        while (true) {
            try {
                $stmt = self::startStatement($pdo, $sql);
                break;
            } catch (\PDOException $error) {
                $info = $error->errorInfo;
                if (
                    !($info is vec<_>) ||
                    ($info[1] ?? null) !== 5 /* SQLITE_BUSY */ ||
                    $inside_transaction ||
                    \clock_gettime_ns(\CLOCK_MONOTONIC) >= $deadline
                ) {
                    throw $error;
                }
                await \HH\Asio\usleep(10000);
            }
        }

        $rows = vec[];
        if ($stmt->columnCount() > 0) {
            while (true) {
                $row = $stmt->fetch(\PDO::FETCH_ASSOC);
                if ($row === false) break;
                $fields = dict[];
                foreach (($row as dict<_, _>) as $name => $value) {
                    $fields[(string)$name] = $value;
                }
                $rows[] = $fields;
            }
        }
        return shape('rows' => $rows, 'affected' => $stmt->rowCount());
    }

    public async function close(): Awaitable<void> {
        $this->connection = null;
    }
}
