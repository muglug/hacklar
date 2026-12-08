namespace Illuminate\Queue;

/**
 * A driver queue that discards every job. The NullConnector opens it for
 * a connection that Hacklar\JobQueue runs in discard mode, so jobs pushed
 * there, inside a transaction or not, are dropped without being stored.
 */
final class NullQueue extends Queue {
    public function __construct(private string $queue = 'default') {}

    public function outbox(): \Hacklar\QueueOutbox {
        return new \Hacklar\QueueOutbox(
            RedisQueue::OUTBOX,
            null,
            ':null:'.$this->queue,
        );
    }

    <<__Override>>
    public function newJob(
        \Hacklar\QueueJob $_reserved,
        string $_name,
        string $_queue,
        string $_connection,
        ?\Hacklar\QueuedCommand $_command,
        ?\Hacklar\JobPolicy $_policy,
    ): Jobs\Job {
        throw new \LogicException('The null queue never holds a job');
    }

    // Push a raw payload onto the queue: it is discarded.
    public async function publish(
        string $_id,
        string $_name,
        string $_payload,
        int $_at,
    ): Awaitable<void> {}

    // Pop the next job off of the queue: there never is one.
    public async function claim(): Awaitable<?\Hacklar\QueueJob> {
        return null;
    }

    public async function finish(
        \Hacklar\QueueJob $_job,
        ?int $_resumeAt,
    ): Awaitable<void> {}

    <<__Override>>
    public async function clear(): Awaitable<?int> {
        return 0;
    }

    public async function status(): Awaitable<\Hacklar\QueueStatus> {
        return
            shape('ready' => 0, 'delayed' => 0, 'reserved' => 0, 'failed' => 0);
    }

    public async function failed(): Awaitable<vec<\HackCompat\RawRow>> {
        return vec[];
    }

    public async function retry(string $_id): Awaitable<bool> {
        return false;
    }
}
