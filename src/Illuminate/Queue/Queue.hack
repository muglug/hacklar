namespace Illuminate\Queue;

use type Hacklar\{FailedJob, FailedJobData};

/**
 * Laravel's base driver queue, beneath the Hacklar\JobQueue an application
 * pushes to. A driver publishes and claims deliveries (a job name and its
 * payload string), and JobQueue reserves, settles and retries them, so
 * each driver implements publish, claim, finish, postpone and reject
 * where Laravel's drivers implement pushRaw, pop, and their jobs' delete
 * and release. Jobs pushed inside a transaction wait in the driver's
 * outbox until it commits. Each driver queue is opened for one queue name
 * (lane). Laravel's payload creation hooks, job serialization and
 * container accessors are not ported: payloads are the job's own string.
 */
abstract class Queue implements \Illuminate\Contracts\Queue\ClearableQueue {
    use Attributes\ReadsQueueAttributes;

    // The connection name for the queue.
    protected string $connectionName = '';

    // Get the connection name for the queue.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getConnectionName(): string {
        return $this->connectionName;
    }

    // Set the connection name for the queue.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setConnectionName(string $name): this {
        $this->connectionName = $name;
        return $this;
    }

    // Get the size of the queue: its ready, delayed and reserved jobs.
    public async function size(): Awaitable<int> {
        $status = await $this->status();
        return $status['ready'] + $status['delayed'] + $status['reserved'];
    }

    // Get the number of pending jobs.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function pendingSize(): Awaitable<int> {
        return (await $this->status())['ready'];
    }

    // Get the number of delayed jobs.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function delayedSize(): Awaitable<int> {
        return (await $this->status())['delayed'];
    }

    // Get the number of reserved jobs.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function reservedSize(): Awaitable<int> {
        return (await $this->status())['reserved'];
    }

    // Create the job object for a delivery this queue claimed.
    abstract public function newJob(
        \Hacklar\QueueJob $reserved,
        string $name,
        string $queue,
        string $connection,
        ?\Hacklar\QueuedCommand $command,
        ?\Hacklar\JobPolicy $policy,
    ): Jobs\Job;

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
