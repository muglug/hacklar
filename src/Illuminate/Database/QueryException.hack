namespace Illuminate\Database;

use namespace HH\Lib\{Str, Vec};

// A host, or the list of hosts a read or write connection picks from.
case type ConnectionHost = string | vec<string>;

// The configuration a QueryException names in its message.
type ConnectionDetails = shape(
    ?'driver' => ?string,
    ?'name' => ?string,
    ?'host' => ?ConnectionHost,
    ?'port' => ?arraykey,
    ?'database' => ?string,
    ?'unix_socket' => ?string,
);

/**
 * Laravel's QueryException: the driver error a statement raised, with the
 * connection, SQL and bindings. The connection wraps every driver error
 * (PDOException for SQLite, AsyncMysqlQueryException for MySQL) in one.
 * Laravel copies the previous exception's code, a SQLSTATE string for
 * PDO; Hack exception codes are ints, so the code is the MySQL error
 * number for MySQL errors and 0 otherwise, and errorInfo carries the
 * SQLSTATE and driver code for both drivers.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] UniqueConstraintViolationException extends it. */
class QueryException extends \PDOException {
    public string $connectionName;
    protected string $sql;
    protected vec<\HackCompat\Scalar> $bindings;
    public ?string $readWriteType;
    protected ConnectionDetails $connectionDetails;

    public function __construct(
        string $connectionName,
        string $sql,
        vec<\HackCompat\Scalar> $bindings,
        \Exception $previous,
        ConnectionDetails $connectionDetails = shape(),
        ?string $readWriteType = null,
        bool $maskBindings = false,
    ) {
        $this->connectionName = $connectionName;
        $this->sql = $sql;
        $this->bindings = $bindings;
        $this->connectionDetails = $connectionDetails;
        $this->readWriteType = $readWriteType;
        parent::__construct('', self::driverCode($previous), $previous);
        $this->message = $this->formatMessage(
            $connectionName,
            $sql,
            $bindings,
            $previous,
            $maskBindings,
        );
        $this->errorInfo = self::driverErrorInfo($previous);
    }

    // The MySQL error number, or 0.
    private static function driverCode(\Throwable $previous): int {
        return $previous is \AsyncMysqlQueryException
            ? $previous->getResult()->mysql_errno()
            : 0;
    }

    private static function driverErrorInfo(\Throwable $previous): ?vec<mixed> {
        if ($previous is \PDOException) return $previous->errorInfo;
        if ($previous is \AsyncMysqlQueryException) {
            $result = $previous->getResult();
            return vec[
                $result->mysql_errno() === 1062 ? '23000' : 'HY000',
                $result->mysql_errno(),
                $result->mysql_error(),
            ];
        }
        return null;
    }

    protected function formatMessage(
        string $connectionName,
        string $sql,
        vec<\HackCompat\Scalar> $bindings,
        \Throwable $previous,
        bool $maskBindings = false,
    ): string {
        $details = $this->formatConnectionDetails();
        if (!$maskBindings)
            $sql = \Illuminate\Support\Str::replaceArray(
                '?',
                Vec\map($bindings, $binding ==> (string)$binding),
                $sql,
            );
        return $previous->getMessage().
            ' (Connection: '.
            $connectionName.
            $details.
            ', SQL: '.
            $sql.
            ')';
    }

    protected function formatConnectionDetails(): string {
        $details = $this->connectionDetails;
        if (\HH\Lib\C\is_empty(Shapes::toDict($details))) return '';
        $driver = $details['driver'] ?? '';
        $segments = vec[];
        if ($driver !== 'sqlite') {
            $socket = $details['unix_socket'] ?? null;
            if ($socket is nonnull && $socket !== '') {
                $segments[] = 'Socket: '.$socket;
            } else {
                $host = $details['host'] ?? '';
                $segments[] =
                    'Host: '.($host is vec<_> ? Str\join($host, ', ') : $host);
                $segments[] = 'Port: '.(string)($details['port'] ?? '');
            }
        }
        $segments[] = 'Database: '.($details['database'] ?? '');
        return ', '.Str\join($segments, ', ');
    }

    public function getConnectionName(): string {
        return $this->connectionName;
    }

    public function getSql(): string {
        return $this->sql;
    }

    // The SQL with its bindings written in by the connection's grammar.
    public function getRawSql(): string {
        return \Illuminate\Support\Facades\DB::connection(
            $this->getConnectionName(),
        )
            ->writer()
            ->getQueryGrammar()
            ->substituteBindingsIntoRawSql(
                $this->getSql(),
                $this->getBindings(),
            );
    }

    public function getBindings(): vec<\HackCompat\Scalar> {
        return $this->bindings;
    }

    public function getConnectionDetails(): ConnectionDetails {
        return $this->connectionDetails;
    }
}
