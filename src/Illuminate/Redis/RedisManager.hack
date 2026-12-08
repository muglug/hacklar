namespace Illuminate\Redis;

use namespace HH\Lib\C;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Redis\Connections\{Connection, RedisCommandEvent};

/**
 * Laravel's Illuminate\Redis\RedisManager. Laravel builds connections from
 * the database.redis config through the phpredis or Predis connector;
 * here the application adds named Connection instances (the "default"
 * one is given to the constructor), and extend() registers a creator that
 * builds a named connection on first use. Laravel's extend() keys
 * creators by driver; with one native driver, creators are keyed by the
 * connection name, and setDriver() is not ported. The event dispatcher
 * is given to the constructor, as a typed dispatcher cannot be resolved
 * from the container.
 */
final class RedisManager implements \Illuminate\Contracts\Redis\Factory {
    private dict<string, Connection> $connections;
    // The registered custom connection creators.
    private dict<string, (function(): Connection)> $customCreators = dict[];
    // Indicates whether event dispatcher is set on connections.
    protected bool $events = false;

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function __construct(
        Connection $default,
        private ?Dispatcher<RedisCommandEvent> $dispatcher = null,
    ) {
        $this->connections = dict[];
        $this->connections['default'] = $this->configure($default, 'default');
    }

    // Hack-only: add a named connection.
    public function add(string $name, Connection $connection): void {
        invariant($name !== '', 'Redis connection name must not be empty');
        $this->connections[$name] = $this->configure($connection, $name);
    }

    // Hack-only: remove a named connection.
    public function remove(string $name): void {
        invariant(
            $name !== 'default',
            'Cannot remove the default Redis connection',
        );
        unset($this->connections[$name]);
    }

    // Get a Redis connection by name.
    public function connection(?string $name = null): Connection {
        $name ??= 'default';
        $connection = $this->connections[$name] ?? null;
        if ($connection is nonnull) return $connection;
        $connection = $this->resolve($name);
        $this->connections[$name] = $connection;
        return $connection;
    }

    // Resolve the given connection by name.
    public function resolve(?string $name = null): Connection {
        $name ??= 'default';
        $creator = $this->customCreators[$name] ?? null;
        if ($creator is nonnull) return $this->configure($creator(), $name);
        $connection = $this->connections[$name] ?? null;
        if ($connection is nonnull) return $connection;
        throw new \InvalidArgumentException(
            'Redis connection ['.$name.'] not configured.',
        );
    }

    // Configure the given connection to prepare it for commands.
    protected function configure(
        Connection $connection,
        string $name,
    ): Connection {
        $connection->setName($name);
        $dispatcher = $this->dispatcher;
        if ($this->events && $dispatcher is nonnull)
            $connection->setEventDispatcher($dispatcher);
        return $connection;
    }

    // Return all of the created connections.
    public function connections(): dict<string, Connection> {
        return $this->connections;
    }

    // Enable the firing of Redis command events.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function enableEvents(): void {
        $this->events = true;
        $dispatcher = $this->dispatcher;
        if ($dispatcher is null) return;
        foreach ($this->connections as $connection) {
            $connection->setEventDispatcher($dispatcher);
        }
    }

    // Disable the firing of Redis command events.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function disableEvents(): void {
        $this->events = false;
        foreach ($this->connections as $connection) {
            $connection->unsetEventDispatcher();
        }
    }

    // Disconnect the given connection and remove it from the local cache.
    // Only connections built by an extend() creator are rebuilt on next
    // use; an added connection is kept.
    public function purge(?string $name = null): void {
        $name ??= 'default';
        if (C\contains_key($this->customCreators, $name))
            unset($this->connections[$name]);
    }

    // Register a custom connection creator under a connection name.
    public function extend(
        string $driver,
        (function(): Connection) $callback,
    ): this {
        $this->customCreators[$driver] = $callback;
        return $this;
    }
}
