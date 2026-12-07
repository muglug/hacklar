namespace Hacklar\Database;

use namespace HH\Lib\C;
final class DatabaseManager {
    private dict<string, \Hacklar\ReadWriteConnection> $connections = dict[];
    public function add(
        string $name,
        \Hacklar\Database\Connection $writer,
        ?\Hacklar\Database\Connection $reader,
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
    public function connection(string $name): \Hacklar\ReadWriteConnection {
        $connection = $this->connections[$name] ?? null;
        if ($connection is null)
            throw new \InvalidArgumentException(
                'Unknown database connection: '.$name,
            );
        return $connection;
    }
}
