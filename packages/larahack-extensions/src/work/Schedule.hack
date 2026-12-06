namespace Lara;
final class Schedule {
    public function __construct(private \Illuminate\Database\Connection $db) {}

    // Invoke on each tick. Concurrent runners enqueue at most once per interval.
    public async function every(
        string $name,
        int $interval,
        int $now,
        \Lara\JobQueue $jobs,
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
        ?(function(\Lara\Transaction): Awaitable<void>) $onClaim = null,
    ): Awaitable<bool> {
        invariant($interval > 0 && $now >= 0, 'Invalid schedule');
        $slot = $now - $now % $interval;
        return await $this->db->transaction(
            async $tx ==> {
                $key = \hash('sha256', $name) as string;
                $mysql = $tx->dialect() === \Lara\Dialect::MYSQL;
                await $tx->execute(
                    \Lara\Sql::raw(
                        'INSERT INTO lara_schedule (id,last_slot) VALUES (',
                    )
                        ->then(\Lara\Sql::value($key))
                        ->then(\Lara\Sql::raw(', -1)'))
                        ->then(
                            $mysql
                                ? \Lara\Sql::raw(
                                    ' ON DUPLICATE KEY UPDATE id = id',
                                )
                                : \Lara\Sql::raw(' ON CONFLICT(id) DO NOTHING'),
                        ),
                );
                $claim = await $tx->execute(
                    \Lara\Sql::raw('UPDATE lara_schedule SET last_slot = ')
                        ->then(\Lara\Sql::value($slot))
                        ->then(\Lara\Sql::raw(' WHERE id = '))
                        ->then(\Lara\Sql::value($key))
                        ->then(\Lara\Sql::raw(' AND last_slot < '))
                        ->then(\Lara\Sql::value($slot)),
                );
                if ($claim['affected'] === 0) return false;
                if ($onClaim is nonnull) await $onClaim($tx);
                return true;
            },
            1,
            $this->db->dialect() === \Lara\Dialect::SQLITE,
        );
    }
}
