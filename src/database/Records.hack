namespace Lara;

case type RecordConnection = Database | Transaction | ReadWriteConnection;

enum RecordEvent: string {
  CREATED = 'created';
  UPDATED = 'updated';
  DELETED = 'deleted';
}

// Each callback receives the transaction holding the record. Queue external work
// through this transaction when its delivery depends on a successful commit.
abstract class Records<TKey, TRow as nonnull, TInsert, TUpdate> {
  private vec<(function(Transaction, TInsert): Awaitable<TInsert>)> $creating =
    vec[];
  private vec<(function(Transaction, TRow, TUpdate): Awaitable<TUpdate>)>
    $updating = vec[];
  private vec<(function(Transaction, TRow): Awaitable<void>)> $deleting = vec[];
  private vec<(function(
    Transaction,
    RecordEvent,
    ?TRow,
    ?TRow,
  ): Awaitable<void>)> $listeners = vec[];

  public function __construct(private RecordConnection $db) {}
  abstract protected function insertRecord(
    Transaction $tx,
    TInsert $values,
  ): Awaitable<TKey>;
  abstract protected function fetch(
    Transaction $tx,
    TKey $key,
  ): Awaitable<?TRow>;
  abstract protected function updateRecord(
    Transaction $tx,
    TKey $key,
    TUpdate $changes,
  ): Awaitable<TKey>;
  abstract protected function deleteRecord(
    Transaction $tx,
    TKey $key,
  ): Awaitable<void>;

  public function creating(
    (function(Transaction, TInsert): Awaitable<TInsert>) $hook,
  ): void {
    $this->creating[] = $hook;
  }
  public function updating(
    (function(Transaction, TRow, TUpdate): Awaitable<TUpdate>) $hook,
  ): void {
    $this->updating[] = $hook;
  }
  public function deleting(
    (function(Transaction, TRow): Awaitable<void>) $hook,
  ): void {
    $this->deleting[] = $hook;
  }
  public function listen(
    (function(
      Transaction,
      RecordEvent,
      ?TRow,
      ?TRow,
    ): Awaitable<void>) $listener,
  ): void {
    $this->listeners[] = $listener;
  }

  private async function required(Transaction $tx, TKey $key): Awaitable<TRow> {
    $row = await $this->fetch($tx, $key);
    if ($row is null)
      throw new \OutOfBoundsException('Model record does not exist');
    return $row;
  }
  private async function notify(
    Transaction $tx,
    RecordEvent $event,
    ?TRow $old,
    ?TRow $new,
  ): Awaitable<void> {
    foreach ($this->listeners as $listener)
      await $listener($tx, $event, $old, $new);
  }
  private function write<T>(
    (function(Transaction): Awaitable<T>) $action,
  ): Awaitable<T> {
    $db = $this->db;
    if ($db is Transaction) return $db->guard($action);
    return $db->transaction($action, $db->dialect() === Dialect::SQLITE);
  }
  public function create(TInsert $values): Awaitable<TRow> {
    return $this->write(
      async $tx ==> {
        foreach ($this->creating as $hook)
          $values = await $hook($tx, $values);
        $key = await $this->insertRecord($tx, $values);
        $new = await $this->required($tx, $key);
        await $this->notify($tx, RecordEvent::CREATED, null, $new);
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
        await $this->notify($tx, RecordEvent::UPDATED, $old, $new);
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
        await $this->notify($tx, RecordEvent::DELETED, $old, null);
      },
    );
  }
}
