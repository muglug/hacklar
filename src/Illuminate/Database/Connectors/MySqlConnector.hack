namespace Illuminate\Database\Connectors;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Database\ConnectionConfig;
use type Hacklar\Sql;

/**
 * Laravel's MySqlConnector over HHVM's async MySQL client, which takes the
 * host, port, database and credentials directly in place of a DSN; a unix
 * socket is not supported by the client. Session settings are written as
 * bound literals, and the isolation level comes from a fixed list, as raw
 * SQL is built only from literals.
 *
 * open() is a Hack-only shortcut that connects and wraps the driver in a
 * MySqlConnection, firing ConnectionEstablished when given a dispatcher.
 */
<<__Sealed(MariaDbConnector::class)>>
class MySqlConnector extends Connector implements ConnectorInterface {
    public static async function open(
        string $host,
        int $port,
        string $database,
        string $user,
        string $password,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?\Illuminate\Events\Dispatcher<
            \Illuminate\Database\ConnectionDispatchedEvent,
        > $events = null,
    ): Awaitable<\Illuminate\Database\MySqlConnection> {
        $connection = await \AsyncMysqlClient::connect(
            $host,
            $port,
            $database,
            $user,
            $password,
        );
        $db = new \Illuminate\Database\MySqlConnection(
            new \HackCompat\Database\MySqlDriver($connection),
            $database,
            '',
            dict[
                'driver' => 'mysql',
                'host' => $host,
                'port' => $port,
                'database' => $database,
            ],
        );
        if ($events is nonnull) {
            $db->setEventDispatcher($events);
            await $events->dispatch(
                new \Illuminate\Database\Events\ConnectionEstablished($db),
            );
        }
        return $db;
    }

    public async function connect(
        ConnectionConfig $config,
    ): Awaitable<\Hacklar\Driver> {
        $driver = await $this->createMysqlConnection($config);
        await $this->configureConnection($driver, $config);
        return $driver;
    }

    protected async function createMysqlConnection(
        ConnectionConfig $config,
    ): Awaitable<\HackCompat\Database\MySqlDriver> {
        $host = $config['host'] ?? '127.0.0.1';
        if ($host is vec<_>) $host = C\firstx($host);
        $port = static::stringOption($config, 'port');
        $open = () ==> \AsyncMysqlClient::connect(
            (string)$host,
            $port is null ? 3306 : (int)$port,
            static::stringOption($config, 'database') ?? '',
            static::stringOption($config, 'username') ?? '',
            static::stringOption($config, 'password') ?? '',
        );
        try {
            $connection = await $open();
        } catch (\Exception $e) {
            if (!$this->causedByLostConnection($e)) throw $e;
            $connection = await $open();
        }
        return new \HackCompat\Database\MySqlDriver($connection);
    }

    protected async function configureConnection(
        \Hacklar\Driver $connection,
        ConnectionConfig $config,
    ): Awaitable<void> {
        $isolation = static::stringOption($config, 'isolation_level');
        if ($isolation is nonnull)
            await $connection->execute(
                Sql::raw('SET SESSION TRANSACTION ISOLATION LEVEL ')->then(
                    self::isolationLevel($isolation),
                ),
            );
        $statements = vec[];
        $charset = static::stringOption($config, 'charset');
        if ($charset is nonnull) {
            $collation = static::stringOption($config, 'collation');
            $names = Sql::raw('NAMES ')->then(Sql::literal($charset));
            $statements[] = $collation is null
                ? $names
                : $names->then(Sql::raw(' COLLATE '))
                    ->then(Sql::literal($collation));
        }
        $timezone = static::stringOption($config, 'timezone');
        if ($timezone is nonnull)
            $statements[] =
                Sql::raw('time_zone=')->then(Sql::literal($timezone));
        $sqlMode = await $this->getSqlMode($connection, $config);
        if ($sqlMode is nonnull)
            $statements[] =
                Sql::raw('SESSION sql_mode=')->then(Sql::literal($sqlMode));
        if (!C\is_empty($statements))
            await $connection->execute(
                Sql::raw('SET ')->then(Sql::join($statements, Sql::raw(', '))),
            );
    }

    private static function isolationLevel(string $level): Sql {
        switch (Str\uppercase($level)) {
            case 'READ UNCOMMITTED':
                return Sql::raw('READ UNCOMMITTED');
            case 'READ COMMITTED':
                return Sql::raw('READ COMMITTED');
            case 'REPEATABLE READ':
                return Sql::raw('REPEATABLE READ');
            case 'SERIALIZABLE':
                return Sql::raw('SERIALIZABLE');
            default:
                throw new \InvalidArgumentException(
                    'Unknown isolation level ['.$level.'].',
                );
        }
    }

    protected async function getSqlMode(
        \Hacklar\Driver $connection,
        ConnectionConfig $config,
    ): Awaitable<?string> {
        $modes = $config['modes'] ?? null;
        if ($modes is Traversable<_>)
            return Str\join(Vec\map($modes, $mode ==> (string)$mode), ',');
        if (!C\contains_key($config, 'strict')) return null;
        if (!static::truthy($config['strict'] ?? null))
            return 'NO_ENGINE_SUBSTITUTION';
        $version = static::stringOption($config, 'version');
        if ($version is null) {
            $result =
                await $connection->execute(Sql::raw('SELECT VERSION() AS v'));
            $version = (string)($result['rows'][0]['v'] ?? '');
        }
        if (\version_compare($version, '8.0.11', '>='))
            return
                'ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION';
        return
            'ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_AUTO_CREATE_USER,NO_ENGINE_SUBSTITUTION';
    }
}
