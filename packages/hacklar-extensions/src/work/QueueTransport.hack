namespace Hacklar;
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
    private function partition(): \Hacklar\Sql {
        return $this->scope is null
            ? \Hacklar\Sql::compare(
                'queue_name',
                \Hacklar\Comparison::EQ,
                $this->queue,
            )
            : \Hacklar\Sql::compare(
                'scope',
                \Hacklar\Comparison::EQ,
                $this->scope,
            );
    }
    public function put(
        \Hacklar\Executor $db,
        string $id,
        string $name,
        string $payload,
        int $at,
    ): Awaitable<void> {
        return $this->putMany($db, vec[
            shape(
                'id' => $id,
                'name' => $name,
                'payload' => $payload,
                'at' => $at,
            ),
        ]);
    }
    public async function putMany(
        \Hacklar\Executor $db,
        vec<\Hacklar\QueueMessage> $messages,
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
            await \Hacklar\Writes::insert($db, $this->table, $rows);
        }
    }

    public async function staged(
        \Hacklar\Executor $db,
        string $id,
    ): Awaitable<bool> {
        $query = \Hacklar\Sql::raw('SELECT id FROM ')
            ->then(\Hacklar\Sql::identifier($this->table))
            ->then(\Hacklar\Sql::raw(' WHERE id = '))
            ->then(\Hacklar\Sql::value($id));
        $query =
            $query->then(\Hacklar\Sql::raw(' AND '))->then($this->partition());
        return (await $db->execute($query))['rows'] !== vec[];
    }

    public async function clear(\Hacklar\Executor $db): Awaitable<int> {
        $query = \Hacklar\Sql::raw('DELETE FROM ')
            ->then(\Hacklar\Sql::identifier($this->table))
            ->then(\Hacklar\Sql::raw(' WHERE attempts = 0 AND '))
            ->then($this->partition());
        return (await $db->execute($query))['affected'];
    }

    public async function forgetFailed(
        \Hacklar\Executor $db,
        string $id,
    ): Awaitable<void> {
        await \Hacklar\QueueTransport::removeFailed(
            $db,
            $this->table,
            $id,
            \time(),
            $this->partition(),
            \Hacklar\Sql::raw('attempts >= 3 AND available <= '),
        );
    }

    public async function counts(
        \Hacklar\Executor $db,
        int $now,
    ): Awaitable<(int, int)> {
        $query = \Hacklar\Sql::raw(
            'SELECT COUNT(*) AS total, SUM(CASE WHEN available <= ',
        )
            ->then(\Hacklar\Sql::value($now))
            ->then(\Hacklar\Sql::raw(' THEN 1 ELSE 0 END) AS ready FROM '))
            ->then(\Hacklar\Sql::identifier($this->table))
            ->then(\Hacklar\Sql::raw(' WHERE attempts = 0 AND '))
            ->then($this->partition());
        $row = (await $db->execute($query))['rows'][0] ?? null;
        $ready = \Hacklar\Value::integer($row['ready'] ?? 0);
        return
            tuple($ready, \Hacklar\Value::integer($row['total'] ?? 0) - $ready);
    }

    public async function relay(
        \Illuminate\Database\Connection $db,
        \Hacklar\QueueTransport $transport,
    ): Awaitable<void> {
        $lease = await $db->transaction(
            async $tx ==> {
                $scope = $this->scope;
                $table = \Hacklar\Sql::identifier($this->table);
                $query = \Hacklar\Sql::raw('SELECT * FROM ')->then($table)
                    ->then(
                        \Hacklar\Sql::raw(
                            ' WHERE attempts = 0 AND available <= ',
                        ),
                    )
                    ->then(\Hacklar\Sql::value(\time()));
                $query = $query->then(\Hacklar\Sql::raw(' AND '))
                    ->then($this->partition());
                $query = $query->then(
                    \Hacklar\Sql::raw(' ORDER BY available, id LIMIT 1'),
                );
                if ($tx->dialect() === \Hacklar\Dialect::MYSQL)
                    $query = $query->then(\Hacklar\Sql::raw(' FOR UPDATE'));
                $row = (await $tx->execute($query))['rows'][0] ?? null;
                if ($row is null) return null;
                $id = ($row['id'] ?? null) as string;
                $now = \time();
                $until = $now + 60;
                $queuedAt = \Hacklar\Value::integer($row['queued_at'] ?? $now);
                await $tx->execute(
                    \Hacklar\Sql::raw('UPDATE ')->then($table)
                        ->then(\Hacklar\Sql::raw(' SET available = '))
                        ->then(\Hacklar\Sql::value($until))
                        ->then(\Hacklar\Sql::raw(', queued_at = '))
                        ->then(\Hacklar\Sql::value($queuedAt))
                        ->then(\Hacklar\Sql::raw(' WHERE id = '))
                        ->then(\Hacklar\Sql::value($id)),
                );
                $payload = ($row['payload'] ?? null) as string;
                if ($scope is nonnull)
                    $payload = \base64_decode($payload, true) as string;
                return shape(
                    'queued_at' => $queuedAt,
                    'offset' =>
                        \Hacklar\Value::integer($row['offset_attempts'] ?? 0),
                    'id' => $id,
                    'name' => ($row['name'] ?? null) as string,
                    'payload' => $payload,
                    'until' => $until,
                );
            },
            1,
            $db->dialect() === \Hacklar\Dialect::SQLITE,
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
            \Hacklar\Sql::raw('DELETE FROM ')
                ->then(\Hacklar\Sql::identifier($this->table))
                ->then(\Hacklar\Sql::raw(' WHERE attempts = 0 AND id = '))
                ->then(\Hacklar\Sql::value($lease['id']))
                ->then(\Hacklar\Sql::raw(' AND available = '))
                ->then(\Hacklar\Sql::value($lease['until'])),
        );

    }
}

abstract class QueueTransport {
    abstract public function outbox(): \Hacklar\QueueOutbox;
    abstract public function publish(
        string $id,
        string $name,
        string $payload,
        int $at,
    ): Awaitable<void>;
    public async function publishMessage(
        \Hacklar\QueueMessage $message,
    ): Awaitable<void> {
        await $this->publish(
            $message['id'],
            $message['name'],
            $message['payload'],
            $message['at'],
        );
    }
    public async function publishMany(
        vec<\Hacklar\QueueMessage> $messages,
    ): Awaitable<void> {
        foreach ($messages as $message)
            await $this->publishMessage($message);
    }
    abstract public function claim(): Awaitable<?\Hacklar\QueueJob>;
    abstract public function finish(
        \Hacklar\QueueJob $job,
        ?int $resumeAt,
    ): Awaitable<void>;
    public function retryAfter(): int {
        return 60;
    }
    public async function hold(
        \Hacklar\QueueJob $_job,
        int $_seconds,
    ): Awaitable<void> {}
    public async function postpone(
        \Hacklar\QueueJob $job,
        int $at,
    ): Awaitable<void> {
        await $this->finish($job, $at);
    }
    public async function reject(
        \Hacklar\QueueJob $_job,
        ?\Throwable $_failure = null,
    ): Awaitable<void> {}
    public async function forgetFailed(
        ?string $_id,
        int $_before,
    ): Awaitable<int> {
        throw new \LogicException(
            'This transport has no failed-job retention API',
        );
    }
    public static async function removeFailed(
        \Hacklar\Executor $db,
        string $table,
        ?string $id,
        int $before,
        \Hacklar\Sql $partition,
        \Hacklar\Sql $failed,
    ): Awaitable<int> {
        $sql = \Hacklar\Sql::raw('DELETE FROM ')
            ->then(\Hacklar\Sql::identifier($table))
            ->then(\Hacklar\Sql::raw(' WHERE '))
            ->then($failed)
            ->then(\Hacklar\Sql::value($before));
        if ($id is nonnull)
            $sql = $sql->then(\Hacklar\Sql::raw(' AND id = '))
                ->then(\Hacklar\Sql::value($id));
        $sql = $sql->then(\Hacklar\Sql::raw(' AND '))->then($partition);
        return (await $db->execute($sql))['affected'];
    }
    public async function clear(): Awaitable<?int> {
        throw new \LogicException(
            'This queue transport does not support clearing',
        );
    }

    abstract public function status(): Awaitable<\Hacklar\QueueStatus>;
    abstract public function failed(): Awaitable<vec<\HackCompat\RawRow>>;

    public async function failedData(
        ?string $id,
    ): Awaitable<vec<FailedJobData>> {
        $rows = await $this->failed();
        $jobs = vec[];
        foreach ($rows as $row) {
            if ($id is null || ($row['id'] ?? null) === $id)
                $jobs[] = FailedJob::data($row);
        }
        return $jobs;
    }

    public async function failedCount(): Awaitable<int> {
        return \HH\Lib\C\count(await $this->failed());
    }

    abstract public function retry(string $id): Awaitable<bool>;
}
