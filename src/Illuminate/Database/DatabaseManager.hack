namespace Illuminate\Database;

use namespace HH\Lib\{C, Vec};
final class DatabaseManager implements ConnectionResolverInterface {
    private dict<string, \Hacklar\ReadWriteConnection> $connections = dict[];
    private dict<string, vec<\Illuminate\Database\Connection>> $handles =
        dict[];
    private ?string $default = null;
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

    public function getDefaultConnection(): string {
        return $this->default ?? (C\first_key($this->connections) ?? '');
    }

    public function setDefaultConnection(string $name): void {
        $this->default = $name;
    }

    public function getConnections(
    ): dict<string, \Hacklar\ReadWriteConnection> {
        return $this->connections;
    }

    // Closes the named connection's handles. Connections are built by the
    // caller, so a closed one is not reopened; purge it and add it again.
    public async function disconnect(?string $name = null): Awaitable<void> {
        $name ??= $this->getDefaultConnection();
        foreach ($this->handles[$name] ?? vec[] as $handle)
            await $handle->close();
    }

    // Disconnects and forgets the named connection.
    public async function purge(?string $name = null): Awaitable<void> {
        $name ??= $this->getDefaultConnection();
        await $this->disconnect($name);
        unset($this->connections[$name]);
        unset($this->handles[$name]);
        if ($this->default === $name) $this->default = null;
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
}
