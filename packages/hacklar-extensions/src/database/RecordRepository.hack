namespace Hacklar;
// Each callback receives the transaction holding the record. Queue external work
// through this transaction when its delivery depends on a successful commit.
abstract class RecordRepository<TKey, TRow as nonnull, TInsert, TUpdate> {
    private vec<(function(\Hacklar\Transaction, TInsert): Awaitable<TInsert>)>
        $creating = vec[];
    private vec<(function(
        \Hacklar\Transaction,
        TRow,
        TUpdate,
    ): Awaitable<TUpdate>)> $updating = vec[];
    private vec<(function(\Hacklar\Transaction, TRow): Awaitable<void>)>
        $deleting = vec[];
    private vec<(function(
        \Hacklar\Transaction,
        \Hacklar\RecordEvent,
        ?TRow,
        ?TRow,
    ): Awaitable<void>)> $listeners = vec[];

    public function __construct(private \Hacklar\RecordConnection $db) {}
    abstract protected function insertRecord(
        \Hacklar\Transaction $tx,
        TInsert $values,
    ): Awaitable<TKey>;
    abstract protected function fetch(
        \Hacklar\Transaction $tx,
        TKey $key,
    ): Awaitable<?TRow>;
    abstract protected function updateRecord(
        \Hacklar\Transaction $tx,
        TKey $key,
        TUpdate $changes,
    ): Awaitable<TKey>;
    abstract protected function deleteRecord(
        \Hacklar\Transaction $tx,
        TKey $key,
    ): Awaitable<void>;

    public function creating(
        (function(\Hacklar\Transaction, TInsert): Awaitable<TInsert>) $hook,
    ): void {
        $this->creating[] = $hook;
    }
    public function updating(
        (function(
            \Hacklar\Transaction,
            TRow,
            TUpdate,
        ): Awaitable<TUpdate>) $hook,
    ): void {
        $this->updating[] = $hook;
    }
    public function deleting(
        (function(\Hacklar\Transaction, TRow): Awaitable<void>) $hook,
    ): void {
        $this->deleting[] = $hook;
    }
    public function listen(
        (function(
            \Hacklar\Transaction,
            \Hacklar\RecordEvent,
            ?TRow,
            ?TRow,
        ): Awaitable<void>) $listener,
    ): void {
        $this->listeners[] = $listener;
    }

    private async function required(
        \Hacklar\Transaction $tx,
        TKey $key,
    ): Awaitable<TRow> {
        $row = await $this->fetch($tx, $key);
        if ($row is null)
            throw new \OutOfBoundsException('Model record does not exist');
        return $row;
    }
    private async function notify(
        \Hacklar\Transaction $tx,
        \Hacklar\RecordEvent $event,
        ?TRow $old,
        ?TRow $new,
    ): Awaitable<void> {
        foreach ($this->listeners as $listener)
            await $listener($tx, $event, $old, $new);
    }
    private function write<T>(
        (function(\Hacklar\Transaction): Awaitable<T>) $action,
    ): Awaitable<T> {
        $db = $this->db;
        if ($db is \Hacklar\Transaction) return $db->guard($action);
        return $db->transaction(
            $action,
            1,
            $db->dialect() === \Hacklar\Dialect::SQLITE,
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
                    \Hacklar\RecordEvent::CREATED,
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
                    \Hacklar\RecordEvent::UPDATED,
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
                    \Hacklar\RecordEvent::DELETED,
                    $old,
                    null,
                );
            },
        );
    }
}
