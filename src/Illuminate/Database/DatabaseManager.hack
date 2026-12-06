namespace Illuminate\Database;

use namespace HH\Lib\C;
final class DatabaseManager {
    private dict<string, \Lara\ReadWriteConnection> $connections = dict[];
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
            new \Lara\ReadWriteConnection($writer, $reader, $sticky);
    }
    public function connection(string $name): \Lara\ReadWriteConnection {
        $connection = $this->connections[$name] ?? null;
        if ($connection is null)
            throw new \InvalidArgumentException(
                'Unknown database connection: '.$name,
            );
        return $connection;
    }
}
