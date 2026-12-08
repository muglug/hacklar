namespace Illuminate\Queue;

use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\Events\QueueFailedOver;

/**
 * Pushes to the first of its driver queues that accepts the job, and
 * dispatches QueueFailedOver for each connection that newly failed. Jobs
 * are claimed, settled, counted and retried on the first queue, as in
 * Laravel. The FailoverConnector resolves the connections through the
 * queue manager when the connection opens; each must be a driver queue,
 * since the built-in database, sync and discard connections have none.
 */
final class FailoverQueue extends Queue {
    // The connections that failed the last push.
    protected keyset<string> $failingQueues = keyset[];

    public function __construct(
        public vec<(string, Queue)> $connections,
        public ?Dispatcher<QueueFailedOver> $events = null,
    ) {
        invariant($connections !== vec[], 'A failover queue needs connections');
    }

    private function primary(): Queue {
        return $this->connections[0][1];
    }

    public function outbox(): \Hacklar\QueueOutbox {
        return $this->primary()->outbox();
    }

    <<__Override>>
    public function newJob(
        \Hacklar\QueueJob $reserved,
        string $name,
        string $queue,
        string $connection,
        ?\Hacklar\QueuedCommand $command,
        ?\Hacklar\JobPolicy $policy,
    ): Jobs\Job {
        return $this->primary()
            ->newJob($reserved, $name, $queue, $connection, $command, $policy);
    }

    // Push the job onto the first connection that accepts it.
    public async function publish(
        string $id,
        string $name,
        string $payload,
        int $at,
    ): Awaitable<void> {
        await $this->attemptOnAllConnections(
            $name,
            $queue ==> $queue->publish($id, $name, $payload, $at),
        );
    }

    <<__Override>>
    public async function publishMessage(
        \Hacklar\QueueMessage $message,
    ): Awaitable<void> {
        await $this->attemptOnAllConnections(
            $message['name'],
            $queue ==> $queue->publishMessage($message),
        );
    }

    // Attempt the given push on each connection until one succeeds.
    protected async function attemptOnAllConnections(
        string $job,
        (function(Queue): Awaitable<void>) $push,
    ): Awaitable<void> {
        $lastException = null;
        $failedQueues = keyset[];
        try {
            foreach ($this->connections as list($connection, $queue)) {
                try {
                    await $push($queue);
                    return;
                } catch (\Throwable $e) {
                    $lastException = $e;
                    $failedQueues[] = $connection;
                    $events = $this->events;
                    if (
                        $events is nonnull &&
                        !\HH\Lib\C\contains_key(
                            $this->failingQueues,
                            $connection,
                        )
                    )
                        await $events->dispatch(
                            new QueueFailedOver($connection, $job, $e),
                        );
                }
            }
        } finally {
            $this->failingQueues = $failedQueues;
        }
        throw $lastException ??
            new \RuntimeException('All failover queue connections failed.');
    }

    public async function claim(): Awaitable<?\Hacklar\QueueJob> {
        return await $this->primary()->claim();
    }

    public async function finish(
        \Hacklar\QueueJob $job,
        ?int $resumeAt,
    ): Awaitable<void> {
        await $this->primary()->finish($job, $resumeAt);
    }

    <<__Override>>
    public function retryAfter(): int {
        return $this->primary()->retryAfter();
    }

    <<__Override>>
    public async function hold(
        \Hacklar\QueueJob $job,
        int $seconds,
    ): Awaitable<void> {
        await $this->primary()->hold($job, $seconds);
    }

    <<__Override>>
    public async function postpone(
        \Hacklar\QueueJob $job,
        int $at,
    ): Awaitable<void> {
        await $this->primary()->postpone($job, $at);
    }

    <<__Override>>
    public async function reject(
        \Hacklar\QueueJob $job,
        ?\Throwable $failure = null,
    ): Awaitable<void> {
        await $this->primary()->reject($job, $failure);
    }

    <<__Override>>
    public async function forgetFailed(
        ?string $id,
        int $before,
    ): Awaitable<int> {
        return await $this->primary()->forgetFailed($id, $before);
    }

    <<__Override>>
    public async function clear(): Awaitable<?int> {
        return await $this->primary()->clear();
    }

    public async function status(): Awaitable<\Hacklar\QueueStatus> {
        return await $this->primary()->status();
    }

    public async function failed(): Awaitable<vec<\HackCompat\RawRow>> {
        return await $this->primary()->failed();
    }

    <<__Override>>
    public async function failedData(
        ?string $id,
    ): Awaitable<vec<\Hacklar\FailedJobData>> {
        return await $this->primary()->failedData($id);
    }

    <<__Override>>
    public async function failedCount(): Awaitable<int> {
        return await $this->primary()->failedCount();
    }

    public async function retry(string $id): Awaitable<bool> {
        return await $this->primary()->retry($id);
    }
}
