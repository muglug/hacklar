namespace Lara;

type QueueJob = shape(
  'id' => string,
  'name' => string,
  'payload' => string,
  'token' => string,
  ?'attempts' => int,
  ?'queued_at' => int,
  ?'agent_id' => string,
  ?'started' => float,
);

type QueueMessage = shape(
  'id' => string,
  'name' => string,
  'payload' => string,
  'at' => int,
  ?'queued_at' => int,
  ?'offset' => int,
);

final class QueueBatchFailure extends \RuntimeException {
  public function __construct(
    public vec<string> $accepted,
    public vec<string> $failed,
  ) {
    parent::__construct('Some queue messages were rejected');
  }
}

type QueueStatus =
  shape('ready' => int, 'delayed' => int, 'reserved' => int, 'failed' => int);

// A committed outbox entry remains until the transport accepts it.
final class QueueOutbox {
  public function __construct(
    private string $table,
    private ?string $scope,
    private string $queue = 'default',
  ) {}
  public function route(): string {
    return $this->table.':'.($this->scope ?? $this->queue);
  }
  private function partition(): Sql {
    return $this->scope is null
      ? Sql::compare('queue_name', Comparison::EQ, $this->queue)
      : Sql::compare('scope', Comparison::EQ, $this->scope);
  }
  public function put(
    Executor $db,
    string $id,
    string $name,
    string $payload,
    int $at,
  ): Awaitable<void> {
    return $this->putMany($db, vec[
      shape('id' => $id, 'name' => $name, 'payload' => $payload, 'at' => $at),
    ]);
  }
  public async function putMany(
    Executor $db,
    vec<QueueMessage> $messages,
  ): Awaitable<void> {
    foreach (\HH\Lib\Vec\chunk($messages, 100) as $batch) {
      $rows = vec[];
      foreach ($batch as $message) {
        $row = dict[
          'id' => $message['id'],
          'name' => $message['name'],
          'payload' => $message['payload'],
          'available' => $message['at'],
          'attempts' => 0,
          'queued_at' => $message['queued_at'] ?? \time(),
        ];
        $scope = $this->scope;
        if ($scope is nonnull) {
          $row['scope'] = $scope;
          $row['offset_attempts'] = $message['offset'] ?? 0;
          $row['payload'] = \base64_encode($message['payload']);
        } else $row['queue_name'] = $this->queue;
        $rows[] = $row;
      }
      await Writes::insert($db, $this->table, $rows);
    }
  }

  public async function staged(Executor $db, string $id): Awaitable<bool> {
    $query = Sql::raw('SELECT id FROM ')->then(Sql::identifier($this->table))
      ->then(Sql::raw(' WHERE id = '))
      ->then(Sql::value($id));
    $query = $query->then(Sql::raw(' AND '))->then($this->partition());
    return (await $db->execute($query))['rows'] !== vec[];
  }

  public async function clear(Executor $db): Awaitable<int> {
    $query = Sql::raw('DELETE FROM ')->then(Sql::identifier($this->table))
      ->then(Sql::raw(' WHERE attempts = 0 AND '))
      ->then($this->partition());
    return (await $db->execute($query))['affected'];
  }

  public async function forgetFailed(
    Executor $db,
    string $id,
  ): Awaitable<void> {
    await QueueTransport::removeFailed(
      $db,
      $this->table,
      $id,
      \time(),
      $this->partition(),
      Sql::raw('attempts >= 3 AND available <= '),
    );
  }

  public async function counts(Executor $db, int $now): Awaitable<(int, int)> {
    $query = Sql::raw('SELECT COUNT(*) AS total, SUM(CASE WHEN available <= ')
      ->then(Sql::value($now))
      ->then(Sql::raw(' THEN 1 ELSE 0 END) AS ready FROM '))
      ->then(Sql::identifier($this->table))
      ->then(Sql::raw(' WHERE attempts = 0 AND '))
      ->then($this->partition());
    $row = (await $db->execute($query))['rows'][0] ?? null;
    $ready = Value::integer($row['ready'] ?? 0);
    return tuple($ready, Value::integer($row['total'] ?? 0) - $ready);
  }

  public async function relay(
    Database $db,
    QueueTransport $transport,
  ): Awaitable<void> {
    $lease = await $db->transaction(
      async $tx ==> {
        $scope = $this->scope;
        $table = Sql::identifier($this->table);
        $query = Sql::raw('SELECT * FROM ')->then($table)
          ->then(Sql::raw(' WHERE attempts = 0 AND available <= '))
          ->then(Sql::value(\time()));
        $query = $query->then(Sql::raw(' AND '))->then($this->partition());
        $query = $query->then(Sql::raw(' ORDER BY available, id LIMIT 1'));
        if ($tx->dialect() === Dialect::MYSQL)
          $query = $query->then(Sql::raw(' FOR UPDATE'));
        $row = (await $tx->execute($query))['rows'][0] ?? null;
        if ($row is null) return null;
        $id = ($row['id'] ?? null) as string;
        $now = \time();
        $until = $now + 60;
        $queuedAt = Value::integer($row['queued_at'] ?? $now);
        await $tx->execute(
          Sql::raw('UPDATE ')->then($table)
            ->then(Sql::raw(' SET available = '))
            ->then(Sql::value($until))
            ->then(Sql::raw(', queued_at = '))
            ->then(Sql::value($queuedAt))
            ->then(Sql::raw(' WHERE id = '))
            ->then(Sql::value($id)),
        );
        $payload = ($row['payload'] ?? null) as string;
        if ($scope is nonnull)
          $payload = \base64_decode($payload, true) as string;
        return shape(
          'queued_at' => $queuedAt,
          'offset' => Value::integer($row['offset_attempts'] ?? 0),
          'id' => $id,
          'name' => ($row['name'] ?? null) as string,
          'payload' => $payload,
          'until' => $until,
        );
      },
      $db->dialect() === Dialect::SQLITE,
    );
    if ($lease is null) return;
    await $transport->publishMessage(shape(
      'id' => $lease['id'],
      'name' => $lease['name'],
      'payload' => $lease['payload'],
      'at' => 0,
      'queued_at' => $lease['queued_at'],
      'offset' => $lease['offset'],
    ));
    await $db->execute(
      Sql::raw('DELETE FROM ')->then(Sql::identifier($this->table))
        ->then(Sql::raw(' WHERE attempts = 0 AND id = '))
        ->then(Sql::value($lease['id']))
        ->then(Sql::raw(' AND available = '))
        ->then(Sql::value($lease['until'])),
    );

  }
}

abstract class QueueTransport {
  abstract public function outbox(): QueueOutbox;
  abstract public function publish(
    string $id,
    string $name,
    string $payload,
    int $at,
  ): Awaitable<void>;
  public async function publishMessage(QueueMessage $message): Awaitable<void> {
    await $this->publish(
      $message['id'],
      $message['name'],
      $message['payload'],
      $message['at'],
    );
  }
  public async function publishMany(
    vec<QueueMessage> $messages,
  ): Awaitable<void> {
    foreach ($messages as $message)
      await $this->publishMessage($message);
  }
  abstract public function claim(): Awaitable<?QueueJob>;
  abstract public function finish(
    QueueJob $job,
    ?int $resumeAt,
  ): Awaitable<void>;
  public function retryAfter(): int {
    return 60;
  }
  public async function hold(QueueJob $_job, int $_seconds): Awaitable<void> {}
  public async function postpone(QueueJob $job, int $at): Awaitable<void> {
    await $this->finish($job, $at);
  }
  public async function reject(
    QueueJob $_job,
    ?\Throwable $_failure = null,
  ): Awaitable<void> {}
  public async function forgetFailed(
    ?string $_id,
    int $_before,
  ): Awaitable<int> {
    throw new \LogicException('This transport has no failed-job retention API');
  }
  public static async function removeFailed(
    Executor $db,
    string $table,
    ?string $id,
    int $before,
    Sql $partition,
    Sql $failed,
  ): Awaitable<int> {
    $sql = Sql::raw('DELETE FROM ')->then(Sql::identifier($table))
      ->then(Sql::raw(' WHERE '))
      ->then($failed)
      ->then(Sql::value($before));
    if ($id is nonnull)
      $sql = $sql->then(Sql::raw(' AND id = '))->then(Sql::value($id));
    $sql = $sql->then(Sql::raw(' AND '))->then($partition);
    return (await $db->execute($sql))['affected'];
  }
  public async function clear(): Awaitable<?int> {
    throw new \LogicException('This queue transport does not support clearing');
  }

  abstract public function status(): Awaitable<QueueStatus>;
  abstract public function failed(): Awaitable<vec<RawRow>>;
  abstract public function retry(string $id): Awaitable<bool>;
}
