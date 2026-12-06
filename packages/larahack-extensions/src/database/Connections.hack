namespace Lara;

use namespace HH\Lib\C;
// Raw execute() is always sent to the primary. Builders identify SELECTs at the
// point of construction, including reads that use CTEs or provider functions.
final class ReadWriteConnection
    implements
        \Lara\ReadExecutor,
        \Lara\SavepointExecutor,
        \Lara\TransactionAwareExecutor {
    private bool $wrote = false;
    public function __construct(
        private \Illuminate\Database\Connection $writer,
        private ?\Illuminate\Database\Connection $reader,
        private bool $sticky,
    ) {}
    public function dialect(): \Lara\Dialect {
        return $this->writer->dialect();
    }
    public function execute(\Lara\Sql $sql): Awaitable<\Lara\QueryResult> {
        $this->wrote = true;
        return $this->writer->execute($sql);
    }
    public function select(\Lara\Sql $sql): Awaitable<\Lara\QueryResult> {
        $reader = $this->sticky && $this->wrote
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
        (function(\Lara\Transaction): Awaitable<T>) $work,
        int $attempts = 1,
        bool $immediate = false,
    ): Awaitable<T> {
        $this->wrote = true;
        return $this->writer->transaction($work, $attempts, $immediate);
    }
    public static function read(
        \Lara\Executor $db,
        \Lara\Sql $sql,
        bool $useWritePdo = false,
    ): Awaitable<\Lara\QueryResult> {
        if ($useWritePdo) {
            if ($db is ReadWriteConnection) return $db->writer->execute($sql);
            return $db->execute($sql);
        }
        return
            $db is \Lara\ReadExecutor ? $db->select($sql) : $db->execute($sql);
    }
}
