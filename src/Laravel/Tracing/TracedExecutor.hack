namespace Laravel\Tracing;

use namespace HH\Lib\{C, Str};
final class TracedExecutor
    implements \Hacklar\ReadExecutor, \Hacklar\TransactionAwareExecutor {
    private function __construct(
        private \Hacklar\Executor $db,
        private \Laravel\Tracing\Span $parent,
    ) {}

    public static function wrap(
        \Hacklar\Executor $db,
        ?\Laravel\Tracing\Span $span,
    ): \Hacklar\Executor {
        return $span is null
            ? $db
            : new \Laravel\Tracing\TracedExecutor($db, $span);
    }

    public function dialect(): \Hacklar\Dialect {
        return $this->db->dialect();
    }

    public function currentTransaction(): ?\Hacklar\Transaction {
        $db = $this->db;
        return $db is \Hacklar\TransactionAwareExecutor
            ? $db->currentTransaction()
            : null;
    }

    private async function query(
        \Hacklar\Sql $sql,
        bool $read,
    ): Awaitable<\HackCompat\QueryResult> {
        $verb =
            Str\uppercase(Str\split(Str\trim_left($sql->text()), ' ', 2)[0]);
        if (
            !C\contains(
                keyset[
                    'SELECT',
                    'UPDATE',
                    'DELETE',
                    'INSERT',
                    'CREATE',
                    'DROP',
                    'ALTER',
                ],
                $verb,
            )
        ) $verb = 'SQL';
        $span = $this->parent->child($verb, 3);
        $success = false;
        try {
            $work = $read
                ? \Hacklar\ReadWriteConnection::read($this->db, $sql)
                : $this->db->execute($sql);
            $result = await $work;
            $success = true;
            return $result;
        } finally {
            $span->finish(
                dict[
                    'db.system.name' => (string)$this->db->dialect(),
                    'db.operation.name' => $verb,
                ],
                !$success,
            );
        }
    }
    public function execute(
        \Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult> {
        return $this->query($sql, false);
    }
    public function select(
        \Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult> {
        return $this->query($sql, true);
    }
}
