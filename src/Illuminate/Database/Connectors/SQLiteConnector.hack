namespace Illuminate\Database\Connectors;

use namespace HH\Lib\Str;
use type Illuminate\Database\ConnectionConfig;
use type Hacklar\Sql;

/**
 * Laravel's SQLiteConnector. Pragma values are written as bound literals
 * or integers, and configured pragma names as quoted identifiers, as raw
 * SQL is built only from literals. PDO's busy timeout stays 0: the driver
 * retries a statement while another transaction holds the lock.
 *
 * open() is a Hack-only shortcut that opens (creating) the file, turns on
 * foreign keys and wraps the driver in a SQLiteConnection, firing
 * ConnectionEstablished when given a dispatcher.
 */
final class SQLiteConnector extends Connector implements ConnectorInterface {
    // The executable argument is retained for existing callers.
    public static async function open(
        string $path,
        string $_hhvm = 'hhvm',
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?\Illuminate\Events\Dispatcher<
            \Illuminate\Database\ConnectionDispatchedEvent,
        > $events = null,
    ): Awaitable<\Illuminate\Database\SQLiteConnection> {
        $pdo = new \PDO('sqlite:'.$path);
        $pdo->setAttribute(\PDO::ATTR_ERRMODE, \PDO::ERRMODE_EXCEPTION);
        $pdo->setAttribute(\PDO::ATTR_TIMEOUT, 0);
        $db = new \Illuminate\Database\SQLiteConnection(
            new \HackCompat\Database\SQLiteDriver($pdo),
            $path,
            '',
            dict['driver' => 'sqlite', 'database' => $path],
        );
        await $db->execute(Sql::raw('PRAGMA foreign_keys = ON'));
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
        $options = $this->getOptions($config);
        $path = $this->parseDatabasePath(
            static::stringOption($config, 'database') ?? '',
        );
        $pdo = $this->createConnection('sqlite:'.$path, $config, $options);
        $pdo->setAttribute(\PDO::ATTR_TIMEOUT, 0);
        $connection = new \HackCompat\Database\SQLiteDriver($pdo);
        await $this->configurePragmas($connection, $config);
        await $this->configureForeignKeyConstraints($connection, $config);
        await $this->configureBusyTimeout($connection, $config);
        await $this->configureJournalMode($connection, $config);
        await $this->configureSynchronous($connection, $config);
        return $connection;
    }

    protected function parseDatabasePath(string $path): string {
        $database = $path;
        if (
            $path === ':memory:' ||
            Str\contains($path, '?mode=memory') ||
            Str\contains($path, '&mode=memory') ||
            Str\starts_with($path, 'file:')
        ) return $path;
        $resolved = \realpath($path);
        if (!($resolved is string))
            throw new \Illuminate\Database\SQLiteDatabaseDoesNotExistException(
                $database,
            );
        return $resolved;
    }

    protected async function configurePragmas(
        \Hacklar\Driver $connection,
        ConnectionConfig $config,
    ): Awaitable<void> {
        $pragmas = $config['pragmas'] ?? null;
        if (!($pragmas is KeyedContainer<_, _>)) return;
        foreach ($pragmas as $pragma => $value)
            await $connection->execute(
                Sql::raw('pragma ')
                    ->then(Sql::identifier((string)$pragma))
                    ->then(Sql::raw(' = '))
                    ->then(self::pragmaValue($value)),
            );
    }

    private static function pragmaValue(mixed $value): Sql {
        if ($value is int) return Sql::integer($value);
        if ($value is bool) return Sql::integer($value ? 1 : 0);
        if ($value is string) return Sql::literal($value);
        throw new \InvalidArgumentException('Unsupported pragma value.');
    }

    protected async function configureForeignKeyConstraints(
        \Hacklar\Driver $connection,
        ConnectionConfig $config,
    ): Awaitable<void> {
        if (!\HH\Lib\C\contains_key($config, 'foreign_key_constraints'))
            return;
        await $connection->execute(
            static::truthy($config['foreign_key_constraints'] ?? null)
                ? Sql::raw('pragma foreign_keys = 1')
                : Sql::raw('pragma foreign_keys = 0'),
        );
    }

    protected async function configureBusyTimeout(
        \Hacklar\Driver $connection,
        ConnectionConfig $config,
    ): Awaitable<void> {
        $timeout = static::stringOption($config, 'busy_timeout');
        if ($timeout is null) return;
        await $connection->execute(
            Sql::raw('pragma busy_timeout = ')->then(
                Sql::integer((int)$timeout),
            ),
        );
    }

    protected async function configureJournalMode(
        \Hacklar\Driver $connection,
        ConnectionConfig $config,
    ): Awaitable<void> {
        $mode = static::stringOption($config, 'journal_mode');
        if ($mode is null) return;
        await $connection->execute(
            Sql::raw('pragma journal_mode = ')->then(Sql::literal($mode)),
        );
    }

    protected async function configureSynchronous(
        \Hacklar\Driver $connection,
        ConnectionConfig $config,
    ): Awaitable<void> {
        $synchronous = static::stringOption($config, 'synchronous');
        if ($synchronous is null) return;
        await $connection->execute(
            Sql::raw('pragma synchronous = ')->then(Sql::literal($synchronous)),
        );
    }
}
