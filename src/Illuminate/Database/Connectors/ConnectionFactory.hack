namespace Illuminate\Database\Connectors;

use namespace HH\Lib\{C, Dict, PseudoRandom};
use type Illuminate\Database\{Connection, ConnectionConfig};

/**
 * Laravel's ConnectionFactory: builds a connection from its configuration
 * (optionally a "url"), with the connector and connection class for its
 * driver. Laravel attaches the read side of a read/write configuration to
 * the same connection; here read and write are separate connections that
 * DatabaseManager::add() pairs, so make() returns the write side and
 * makeRead() the read side, or null. Drivers are opened at once rather
 * than lazily. Connection::resolverFor() overrides the connection class
 * for a driver. Only the mysql, mariadb and sqlite drivers are supported.
 */
final class ConnectionFactory {
    use Concerns\ConfiguresPooledConnections;

    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        protected \Illuminate\Contracts\Container\Container $container,
    ) {}

    public async function make(
        ConnectionConfig $config,
        ?string $name = null,
    ): Awaitable<Connection> {
        $config = $this->parseConfig($config, $name);
        if (C\contains_key($config, 'read'))
            return await $this->createReadWriteConnection($config);
        return await $this->createSingleConnection($config);
    }

    // The read side of a read/write configuration, or null.
    public async function makeRead(
        ConnectionConfig $config,
        ?string $name = null,
    ): Awaitable<?Connection> {
        $config = $this->parseConfig($config, $name);
        if (!C\contains_key($config, 'read')) return null;
        return (
            await $this->createSingleConnection($this->getReadConfig($config))
        )->setReadWriteType('read');
    }

    protected function parseConfig(
        ConnectionConfig $config,
        ?string $name,
    ): ConnectionConfig {
        $config = (new \Illuminate\Database\ConfigurationUrlParser())
            ->parseConfiguration($config);
        if (!C\contains_key($config, 'prefix')) $config['prefix'] = '';
        if (!C\contains_key($config, 'name')) $config['name'] = $name;
        return $config;
    }

    protected async function createSingleConnection(
        ConnectionConfig $config,
    ): Awaitable<Connection> {
        $driver = await $this->createConnector($config)->connect($config);
        return $this->createConnection(
            (string)($config['driver'] ?? ''),
            $driver,
            (string)($config['database'] ?? ''),
            (string)($config['prefix'] ?? ''),
            $config,
        );
    }

    protected async function createReadWriteConnection(
        ConnectionConfig $config,
    ): Awaitable<Connection> {
        return (
            await $this->createSingleConnection($this->getWriteConfig($config))
        )->setReadWriteType('write');
    }

    protected function getReadConfig(
        ConnectionConfig $config,
    ): ConnectionConfig {
        return $this->mergeReadWriteConfig(
            $config,
            $this->getReadWriteConfig($config, 'read'),
        );
    }

    protected function getWriteConfig(
        ConnectionConfig $config,
    ): ConnectionConfig {
        return $this->mergeReadWriteConfig(
            $config,
            $this->getReadWriteConfig($config, 'write'),
        );
    }

    // The read or write options; a list of them picks one at random.
    protected function getReadWriteConfig(
        ConnectionConfig $config,
        string $type,
    ): ConnectionConfig {
        $options = $config[$type] ?? null;
        if ($options is vec<_> && !C\is_empty($options))
            $options = $options[PseudoRandom\int(0, C\count($options) - 1)];
        $result = dict[];
        if ($options is KeyedContainer<_, _>) {
            foreach ($options as $key => $value)
                $result[(string)$key] = $value;
        }
        return $result;
    }

    protected function mergeReadWriteConfig(
        ConnectionConfig $config,
        ConnectionConfig $merge,
    ): ConnectionConfig {
        return Dict\filter_keys(
            Dict\merge($config, $merge),
            $key ==> $key !== 'read' && $key !== 'write',
        );
    }

    // The connector for the configured driver.
    public function createConnector(
        ConnectionConfig $config,
    ): ConnectorInterface {
        $driver = $config['driver'] ?? null;
        if ($driver is null)
            throw new \InvalidArgumentException('A driver must be specified.');
        switch ($driver) {
            case 'mysql':
                return new MySqlConnector();
            case 'mariadb':
                return new MariaDbConnector();
            case 'sqlite':
                return new SQLiteConnector();
            default:
                throw new \InvalidArgumentException(
                    'Unsupported driver ['.(string)$driver.'].',
                );
        }
    }

    protected function createConnection(
        string $driver,
        \Hacklar\Driver $connection,
        string $database,
        string $prefix = '',
        ConnectionConfig $config = dict[],
    ): Connection {
        $resolver = Connection::getResolver($driver);
        if ($resolver is nonnull)
            return $resolver($connection, $database, $prefix, $config);
        switch ($driver) {
            case 'mysql':
                return new \Illuminate\Database\MySqlConnection(
                    $connection,
                    $database,
                    $prefix,
                    $config,
                );
            case 'mariadb':
                return new \Illuminate\Database\MariaDbConnection(
                    $connection,
                    $database,
                    $prefix,
                    $config,
                );
            case 'sqlite':
                return new \Illuminate\Database\SQLiteConnection(
                    $connection,
                    $database,
                    $prefix,
                    $config,
                );
            default:
                throw new \InvalidArgumentException(
                    'Unsupported driver ['.$driver.'].',
                );
        }
    }
}
