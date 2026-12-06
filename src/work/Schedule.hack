namespace Lara;

final class Schedule {
  public function __construct(private Database $db) {}

  // Invoke on each tick. Concurrent runners enqueue at most once per interval.
  public async function every(
    string $name,
    int $interval,
    int $now,
    JobQueue $jobs,
    string $job,
    string $payload,
  ): Awaitable<bool> {
    return await $this->claim(
      $name,
      $interval,
      $now,
      async $tx ==> {
        await $jobs->enqueue($tx, $job, $payload, $now);
      },
    );
  }

  public async function claim(
    string $name,
    int $interval,
    int $now,
    ?(function(Transaction): Awaitable<void>) $onClaim = null,
  ): Awaitable<bool> {
    invariant($interval > 0 && $now >= 0, 'Invalid schedule');
    $slot = $now - $now % $interval;
    return await $this->db->transaction(
      async $tx ==> {
        $key = \hash('sha256', $name) as string;
        $mysql = $tx->dialect() === Dialect::MYSQL;
        await $tx->execute(
          Sql::raw('INSERT INTO lara_schedule (id,last_slot) VALUES (')
            ->then(Sql::value($key))
            ->then(Sql::raw(', -1)'))
            ->then(
              $mysql
                ? Sql::raw(' ON DUPLICATE KEY UPDATE id = id')
                : Sql::raw(' ON CONFLICT(id) DO NOTHING'),
            ),
        );
        $claim = await $tx->execute(
          Sql::raw('UPDATE lara_schedule SET last_slot = ')
            ->then(Sql::value($slot))
            ->then(Sql::raw(' WHERE id = '))
            ->then(Sql::value($key))
            ->then(Sql::raw(' AND last_slot < '))
            ->then(Sql::value($slot)),
        );
        if ($claim['affected'] === 0) return false;
        if ($onClaim is nonnull) await $onClaim($tx);
        return true;
      },
      $this->db->dialect() === Dialect::SQLITE,
    );
  }
}
