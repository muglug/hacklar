namespace Illuminate\Database;

use namespace HH\Lib\C;

// A fixed set of named connections, for tests and code without a
// DatabaseManager.
final class ConnectionResolver implements ConnectionResolverInterface {
    private string $default = '';

    public function __construct(
        private dict<string, \Hacklar\Executor> $connections = dict[],
    ) {}

    public function connection(?string $name = null): \Hacklar\Executor {
        $name = $name ?? $this->getDefaultConnection();
        $connection = $this->connections[$name] ?? null;
        if ($connection is null)
            throw new \InvalidArgumentException(
                'Database connection ['.$name.'] not configured.',
            );
        return $connection;
    }

    public function addConnection(
        string $name,
        \Hacklar\Executor $connection,
    ): void {
        $this->connections[$name] = $connection;
    }

    public function hasConnection(string $name): bool {
        return C\contains_key($this->connections, $name);
    }

    public function getDefaultConnection(): string {
        return $this->default;
    }

    public function setDefaultConnection(string $name): void {
        $this->default = $name;
    }
}
