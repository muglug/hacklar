namespace Illuminate\Database;

use namespace HH\Lib\C;
final class DatabaseManager implements ConnectionResolverInterface {
    private dict<string, \Hacklar\ReadWriteConnection> $connections = dict[];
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
        $this->connections[$name] =
            new \Hacklar\ReadWriteConnection($writer, $reader, $sticky);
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
}
