namespace Hacklar;

// Raw execute() is always sent to the primary. Builders identify SELECTs at the
// point of construction, including reads that use CTEs or provider functions.
final class ReadWriteConnection
    implements
        \Hacklar\ReadExecutor,
        \Hacklar\SavepointExecutor,
        \Hacklar\TransactionAwareExecutor {
    private bool $wrote = false;
    public function __construct(
        private \Illuminate\Database\Connection $writer,
        private ?\Illuminate\Database\Connection $reader,
        private bool $sticky,
    ) {}
    // The primary connection, which writes and transactions use.
    public function writer(): \Illuminate\Database\Connection {
        return $this->writer;
    }
    // The read replica, if the pair has one.
    public function reader(): ?\Illuminate\Database\Connection {
        return $this->reader;
    }
    public function dialect(): \Hacklar\Dialect {
        return $this->writer->dialect();
    }
    public function execute(
        \Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult> {
        $this->wrote = true;
        return $this->writer->execute($sql);
    }
    public function select(
        \Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult> {
        // Reads pinned to the writer (usingWritePdo()) or inside one of
        // its transactions stay on it, as do reads after a write when
        // sticky.
        $reader = ($this->sticky && $this->wrote) ||
            $this->writer->readsFromWriteConnection() ||
            $this->writer->transactionLevel() > 0
            ? $this->writer
            : ($this->reader ?? $this->writer);
        return $reader->execute($sql);
    }
    public function withSavepointIfNeeded<T>(
        (function(): Awaitable<T>) $work,
    ): Awaitable<T> {
        return $this->writer->withSavepointIfNeeded($work);
    }

    public function currentTransaction(): ?Transaction {
        return $this->writer->currentTransaction();
    }

    public function transaction<T>(
        (function(\Hacklar\Transaction): Awaitable<T>) $callback,
        int $attempts = 1,
        bool $immediate = false,
    ): Awaitable<T> {
        $this->wrote = true;
        return $this->writer->transaction($callback, $attempts, $immediate);
    }
    public static function read(
        \Hacklar\Executor $db,
        \Hacklar\Sql $sql,
        bool $useWritePdo = false,
    ): Awaitable<\HackCompat\QueryResult> {
        if ($useWritePdo) {
            if ($db is ReadWriteConnection) return $db->writer->execute($sql);
            return $db->execute($sql);
        }
        return $db is \Hacklar\ReadExecutor
            ? $db->select($sql)
            : $db->execute($sql);
    }
}
