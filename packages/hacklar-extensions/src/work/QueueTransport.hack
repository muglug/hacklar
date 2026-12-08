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

type QueueStatus =
    shape('ready' => int, 'delayed' => int, 'reserved' => int, 'failed' => int);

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
