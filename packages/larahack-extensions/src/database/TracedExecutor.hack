namespace Lara;

use namespace HH\Lib\{C, Str};
final class TracedExecutor
    implements \Lara\ReadExecutor, \Lara\TransactionAwareExecutor {
    private function __construct(
        private \Lara\Executor $db,
        private \Lara\Span $parent,
    ) {}

    public static function wrap(
        \Lara\Executor $db,
        ?\Lara\Span $span,
    ): \Lara\Executor {
        return $span is null ? $db : new \Lara\TracedExecutor($db, $span);
    }

    public function dialect(): \Lara\Dialect {
        return $this->db->dialect();
    }

    public function currentTransaction(): ?Transaction {
        $db = $this->db;
        return
            $db is TransactionAwareExecutor ? $db->currentTransaction() : null;
    }

    private async function query(
        \Lara\Sql $sql,
        bool $read,
    ): Awaitable<\Lara\QueryResult> {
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
                ? \Lara\ReadWriteConnection::read($this->db, $sql)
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
    public function execute(\Lara\Sql $sql): Awaitable<\Lara\QueryResult> {
        return $this->query($sql, false);
    }
    public function select(\Lara\Sql $sql): Awaitable<\Lara\QueryResult> {
        return $this->query($sql, true);
    }
}
