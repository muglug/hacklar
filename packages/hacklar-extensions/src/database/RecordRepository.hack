namespace Lara;
// Each callback receives the transaction holding the record. Queue external work
// through this transaction when its delivery depends on a successful commit.
abstract class RecordRepository<TKey, TRow as nonnull, TInsert, TUpdate> {
    private vec<(function(\Lara\Transaction, TInsert): Awaitable<TInsert>)>
        $creating = vec[];
    private vec<(function(
        \Lara\Transaction,
        TRow,
        TUpdate,
    ): Awaitable<TUpdate>)> $updating = vec[];
    private vec<(function(\Lara\Transaction, TRow): Awaitable<void>)>
        $deleting = vec[];
    private vec<(function(
        \Lara\Transaction,
        \Lara\RecordEvent,
        ?TRow,
        ?TRow,
    ): Awaitable<void>)> $listeners = vec[];

    public function __construct(private \Lara\RecordConnection $db) {}
    abstract protected function insertRecord(
        \Lara\Transaction $tx,
        TInsert $values,
    ): Awaitable<TKey>;
    abstract protected function fetch(
        \Lara\Transaction $tx,
        TKey $key,
    ): Awaitable<?TRow>;
    abstract protected function updateRecord(
        \Lara\Transaction $tx,
        TKey $key,
        TUpdate $changes,
    ): Awaitable<TKey>;
    abstract protected function deleteRecord(
        \Lara\Transaction $tx,
        TKey $key,
    ): Awaitable<void>;

    public function creating(
        (function(\Lara\Transaction, TInsert): Awaitable<TInsert>) $hook,
    ): void {
        $this->creating[] = $hook;
    }
    public function updating(
        (function(\Lara\Transaction, TRow, TUpdate): Awaitable<TUpdate>) $hook,
    ): void {
        $this->updating[] = $hook;
    }
    public function deleting(
        (function(\Lara\Transaction, TRow): Awaitable<void>) $hook,
    ): void {
        $this->deleting[] = $hook;
    }
    public function listen(
        (function(
            \Lara\Transaction,
            \Lara\RecordEvent,
            ?TRow,
            ?TRow,
        ): Awaitable<void>) $listener,
    ): void {
        $this->listeners[] = $listener;
    }

    private async function required(
        \Lara\Transaction $tx,
        TKey $key,
    ): Awaitable<TRow> {
        $row = await $this->fetch($tx, $key);
        if ($row is null)
            throw new \OutOfBoundsException('Model record does not exist');
        return $row;
    }
    private async function notify(
        \Lara\Transaction $tx,
        \Lara\RecordEvent $event,
        ?TRow $old,
        ?TRow $new,
    ): Awaitable<void> {
        foreach ($this->listeners as $listener)
            await $listener($tx, $event, $old, $new);
    }
    private function write<T>(
        (function(\Lara\Transaction): Awaitable<T>) $action,
    ): Awaitable<T> {
        $db = $this->db;
        if ($db is \Lara\Transaction) return $db->guard($action);
        return $db->transaction(
            $action,
            1,
            $db->dialect() === \Lara\Dialect::SQLITE,
        );
    }
    public function create(TInsert $values): Awaitable<TRow> {
        return $this->write(
            async $tx ==> {
                foreach ($this->creating as $hook)
                    $values = await $hook($tx, $values);
                $key = await $this->insertRecord($tx, $values);
                $new = await $this->required($tx, $key);
                await $this->notify(
                    $tx,
                    \Lara\RecordEvent::CREATED,
                    null,
                    $new,
                );
                return $new;
            },
        );
    }
    public function update(TKey $key, TUpdate $changes): Awaitable<TRow> {
        return $this->write(
            async $tx ==> {
                $old = await $this->required($tx, $key);
                foreach ($this->updating as $hook)
                    $changes = await $hook($tx, $old, $changes);
                $next = await $this->updateRecord($tx, $key, $changes);
                $new = await $this->required($tx, $next);
                await $this->notify(
                    $tx,
                    \Lara\RecordEvent::UPDATED,
                    $old,
                    $new,
                );
                return $new;
            },
        );
    }
    public function delete(TKey $key): Awaitable<void> {
        return $this->write(
            async $tx ==> {
                $old = await $this->required($tx, $key);
                foreach ($this->deleting as $hook)
                    await $hook($tx, $old);
                await $this->deleteRecord($tx, $key);
                await $this->notify(
                    $tx,
                    \Lara\RecordEvent::DELETED,
                    $old,
                    null,
                );
            },
        );
    }
}
