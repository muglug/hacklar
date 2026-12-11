namespace Illuminate\Database;

use namespace HH\Lib\{C, Dict, Str, Vec};

// Builds the connection of a name or driver, as DatabaseManager::extend()
// takes: the connection's configuration and name.
type ConnectionExtension = (function(
    ConnectionConfig,
    string,
): Awaitable<Connection>);

/**
 * Laravel's DatabaseManager. Connections are \Hacklar\ReadWriteConnection
 * pairs of a write Connection and an optional read one.
 *
 * Opening a driver is async, so connection() returns connections that are
 * already open and does not open them on first use. add() registers a
 * pair the caller built; connectUsing(), build() and reconnect() open one
 * from its configuration (config('database.connections.<name>') of the
 * application, or the configuration build() was given), through the
 * extension registered for the name or driver, or the ConnectionFactory.
 * The connections the manager opens are configured as Laravel's are: the
 * manager's connection event dispatcher (Laravel's application "events"
 * dispatcher, which is untyped there), the bound transactions manager,
 * and a reconnector that reopens the driver from the configuration
 * without disconnecting first, since it may run on the connection's
 * serial queue. The default connection name is the manager's own, falling
 * back to config('database.default') and then the first connection added.
 *
 * The reconnector refreshes one side of a pair by its "name::read" or
 * "name::write" name; connection() takes the pair's name alone. The
 * PostgreSQL "::direct" connection, macros and __call forwarding are left
 * out.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Not final, as in Laravel; tests extend it to reach parseConnectionName(). */
class DatabaseManager implements ConnectionResolverInterface {
    private dict<string, \Hacklar\ReadWriteConnection> $connections = dict[];
    private dict<string, vec<\Illuminate\Database\Connection>> $handles =
        dict[];
    private ?string $default = null;
    private dict<string, ConnectionConfig> $dynamicConnectionConfigurations =
        dict[];
    private dict<string, ConnectionExtension> $extensions = dict[];
    private Reconnector $reconnector;

    public function __construct(
        private ?\Illuminate\Contracts\Container\Container $app = null,
        private ?Connectors\ConnectionFactory $factory = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        private ?\Illuminate\Events\Dispatcher<ConnectionDispatchedEvent>
            $events = null,
    ) {
        $this->reconnector = async (
            Connection $connection,
        ): Awaitable<void> ==> {
            await $this->refreshPdoConnections(
                $connection->getNameWithReadWriteType(),
            );
        };
    }

    public function add(
        string $name,
        \Illuminate\Database\Connection $writer,
        ?\Illuminate\Database\Connection $reader,
        bool $sticky = true,
    ): void {
        invariant(
            $name !== '' && !C\contains_key($this->connections, $name),
            'Duplicate or empty connection name',
        );
        invariant(
            $reader is null || $reader->dialect() === $writer->dialect(),
            'Database engines must match',
        );
        $writer->setName($name);
        if ($reader is nonnull) {
            $reader->setName($name)->setReadWriteType('read');
            $writer->setReadWriteType('write');
        }
        $this->connections[$name] =
            new \Hacklar\ReadWriteConnection($writer, $reader, $sticky);
        $this->handles[$name] =
            $reader is null ? vec[$writer] : vec[$writer, $reader];
    }

    // The named connection, or the default (the first added unless set).
    public function connection(
        ?string $name = null,
    ): \Hacklar\ReadWriteConnection {
        $name = $name ?? $this->getDefaultConnection();
        $connection = $this->connections[$name] ?? null;
        if ($connection is null)
            throw new \InvalidArgumentException(
                'Unknown database connection: '.$name,
            );
        return $connection;
    }

    // Opens a connection from $config under a name derived from it, as
    // Laravel's build() does, replacing an open one of that name.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function build(
        ConnectionConfig $config,
    ): Awaitable<\Hacklar\ReadWriteConnection> {
        $name = $config['name'] ?? null;
        if (!($name is string)) {
            $name = static::calculateDynamicConnectionName($config);
            $config['name'] = $name;
        }
        $this->dynamicConnectionConfigurations[$name] = $config;
        return $this->connectUsing($name, $config, true);
    }

    // "dynamic_" and the md5 of the configuration's keys and scalar values.
    public static function calculateDynamicConnectionName(
        ConnectionConfig $config,
    ): string {
        return 'dynamic_'.
            \md5(Str\join(
                Vec\map_with_key(
                    $config,
                    ($key, $value) ==> $key.
                        (
                            $value is string || $value is int
                                ? (string)$value
                                : ''
                        ),
                ),
                '',
            ));
    }

    // Opens a connection from $config under $name. An open connection of
    // that name is an error, unless $force replaces it.
    public async function connectUsing(
        string $name,
        ConnectionConfig $config,
        bool $force = false,
    ): Awaitable<\Hacklar\ReadWriteConnection> {
        if ($force) await $this->purge($name);
        if (C\contains_key($this->connections, $name))
            throw new \RuntimeException(
                'Cannot establish connection ['.
                $name.
                '] because another connection with that name already exists.',
            );
        list($writer, $reader) = await $this->open($name, $config);
        $this->add(
            $name,
            $writer,
            $reader,
            ($config['sticky'] ?? false) === true,
        );
        await $this->dispatchConnectionEstablishedEvent($writer);
        return $this->connection($name);
    }

    // The connection name and its "read" or "write" type, if it has one.
    protected function parseConnectionName(string $name): (string, ?string) {
        foreach (vec['::read', '::write', '::direct'] as $suffix) {
            if (Str\ends_with($name, $suffix))
                return tuple(
                    Str\strip_suffix($name, $suffix),
                    Str\strip_prefix($suffix, '::'),
                );
        }
        return tuple($name, null);
    }

    // Opens the named connection's write and read sides from its
    // configuration.
    protected function makeConnection(
        string $name,
    ): Awaitable<(Connection, ?Connection)> {
        return $this->open($name, $this->configuration($name));
    }

    private async function open(
        string $name,
        ConnectionConfig $config,
    ): Awaitable<(Connection, ?Connection)> {
        $config = (new ConfigurationUrlParser())->parseConfiguration($config);
        $extension = $this->extensions[$name] ?? null;
        $driver = $config['driver'] ?? null;
        if ($extension is null && $driver is string)
            $extension = $this->extensions[$driver] ?? null;
        if ($extension is nonnull)
            return tuple(
                $this->configure(await $extension($config, $name), null),
                null,
            );
        $factory = $this->factory();
        $writer = await $factory->make($config, $name);
        $reader = await $factory->makeRead($config, $name);
        if ($reader is nonnull) {
            $writer->setReadPdo($this->configure($reader, 'read'));
            $readConfig = $reader->getConfig();
            if ($readConfig is KeyedContainer<_, _>)
                $writer->setReadPdoConfig(
                    Dict\map_keys($readConfig, $key ==> (string)$key),
                );
        }
        return tuple($this->configure($writer, null), $reader);
    }

    private function factory(): Connectors\ConnectionFactory {
        $factory = $this->factory;
        if ($factory is null) {
            $factory = new Connectors\ConnectionFactory(
                $this->app ?? \Illuminate\Container\Container::getInstance(),
            );
            $this->factory = $factory;
        }
        return $factory;
    }

    // The named connection's configuration: build()'s, or the
    // application's config('database.connections.<name>').
    protected function configuration(string $name): ConnectionConfig {
        $config = $this->dynamicConnectionConfigurations[$name] ?? null;
        if ($config is null) {
            $configured = $this->config('database.connections.'.$name);
            if ($configured is KeyedContainer<_, _>)
                $config = Dict\map_keys($configured, $key ==> (string)$key);
        }
        if ($config is null)
            throw new \InvalidArgumentException(
                'Database connection ['.$name.'] not configured.',
            );
        return (new ConfigurationUrlParser())->parseConfiguration($config);
    }

    private function config(string $key): mixed {
        $app = $this->app ?? \Illuminate\Container\Container::getInstance();
        if (!$app->bound<\Illuminate\Config\Repository>()) return null;
        return $app->get<\Illuminate\Config\Repository>()->get($key);
    }

    // Gives a connection the manager's dispatcher, the bound transactions
    // manager and the reconnector, and the read side its type.
    protected function configure(
        Connection $connection,
        ?string $type,
    ): Connection {
        $connection = $this->setPdoForType($connection, $type);
        if ($type is nonnull) $connection->setReadWriteType($type);
        $events = $this->events;
        if ($events is nonnull) $connection->setEventDispatcher($events);
        $app = $this->app ?? \Illuminate\Container\Container::getInstance();
        if ($app->bound<DatabaseTransactionsManager>())
            $connection->setTransactionManager(
                $app->get<DatabaseTransactionsManager>(),
            );
        $connection->setReconnector($this->reconnector);
        return $connection;
    }

    // Fires ConnectionEstablished on the manager's dispatcher.
    protected async function dispatchConnectionEstablishedEvent(
        Connection $connection,
    ): Awaitable<void> {
        $events = $this->events;
        if ($events is nonnull)
            await $events->dispatch(
                new Events\ConnectionEstablished($connection),
            );
    }

    // A read connection reads on itself; a write one has no read side.
    protected function setPdoForType(
        Connection $connection,
        ?string $type = null,
    ): Connection {
        if ($type === 'read' || $type === 'write')
            $connection->setReadPdo(null);
        return $connection;
    }

    public function getDefaultConnection(): string {
        $default = $this->default;
        if ($default is nonnull) return $default;
        $configured = $this->config('database.default');
        if ($configured is string && $configured !== '') return $configured;
        return C\first_key($this->connections) ?? '';
    }

    public function setDefaultConnection(string $name): void {
        $this->default = $name;
    }

    public function getConnections(
    ): dict<string, \Hacklar\ReadWriteConnection> {
        return $this->connections;
    }

    // Closes the named connection's handles. A closed connection reopens
    // through its reconnector on its next statement, when the manager
    // opened it; purge it otherwise.
    public async function disconnect(?string $name = null): Awaitable<void> {
        $name ??= $this->getDefaultConnection();
        foreach ($this->handles[$name] ?? vec[] as $handle)
            await $handle->disconnect();
    }

    // Disconnects and forgets the named connection.
    public async function purge(?string $name = null): Awaitable<void> {
        $name ??= $this->getDefaultConnection();
        await $this->disconnect($name);
        unset($this->connections[$name]);
        unset($this->handles[$name]);
        if ($this->default === $name) $this->default = null;
    }

    // Disconnects the named connection and reopens it from its
    // configuration, or opens it when it is not open yet.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function reconnect(
        ?string $name = null,
    ): Awaitable<\Hacklar\ReadWriteConnection> {
        $name ??= $this->getDefaultConnection();
        list($database, $_) = $this->parseConnectionName($name);
        await $this->disconnect($database);
        if (!C\contains_key($this->connections, $database))
            return await $this->connectUsing(
                $database,
                $this->configuration($database),
            );
        await $this->refreshPdoConnections($database);
        await $this->dispatchConnectionEstablishedEvent(
            $this->connection($database)->writer(),
        );
        return $this->connection($database);
    }

    // Reopens the drivers of the named connection (or of one side of it)
    // from its configuration, keeping the Connection objects.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected async function refreshPdoConnections(
        string $name,
    ): Awaitable<Connection> {
        list($database, $type) = $this->parseConnectionName($name);
        list($freshWriter, $freshReader) =
            await $this->makeConnection($database);
        $handles = $this->handles[$database] ?? vec[];
        $writer = $handles[0] ?? null;
        $reader = $handles[1] ?? null;
        if ($writer is null)
            throw new \InvalidArgumentException(
                'Database connection ['.$database.'] is not open.',
            );
        if ($type !== 'read') $writer->setPdo($freshWriter->getRawPdo());
        if ($reader is nonnull && $freshReader is nonnull && $type !== 'write')
            $reader->setPdo($freshReader->getRawPdo());
        return $type === 'read' && $reader is nonnull ? $reader : $writer;
    }

    // Runs the callback with the named connection as the default.
    public async function usingConnection<T>(
        string $name,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        $previous = $this->default;
        $this->default = $name;
        try {
            return await $callback();
        } finally {
            $this->default = $previous;
        }
    }

    public function supportedDrivers(): vec<string> {
        return Vec\map(
            \Hacklar\Dialect::getValues(),
            $dialect ==> (string)$dialect,
        );
    }

    // Every supported driver is built in, so all are available.
    public function availableDrivers(): vec<string> {
        return $this->supportedDrivers();
    }

    // Registers how to open the connection of a name or driver.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function extend(string $name, ConnectionExtension $resolver): void {
        $this->extensions[$name] = $resolver;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function forgetExtension(string $name): void {
        unset($this->extensions[$name]);
    }

    // The reconnector the connections the manager opens are given.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setReconnector(Reconnector $reconnector): void {
        $this->reconnector = $reconnector;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setApplication(
        \Illuminate\Contracts\Container\Container $app,
    ): this {
        $this->app = $app;
        return $this;
    }
}
