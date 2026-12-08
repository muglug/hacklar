namespace Illuminate\Queue\Jobs;

// A job claimed from a Redis queue.
final class RedisJob extends Job {
    public function __construct(
        string $id,
        string $name,
        string $queue,
        int $number,
        string $connectionName,
        ?\Hacklar\Transaction $transaction,
        ?\Hacklar\QueuedCommand $command,
        ?\Hacklar\JobPolicy $policy,
        string $rawBody,
        protected \Illuminate\Queue\RedisQueue $redis,
        protected \Hacklar\QueueJob $reserved,
    ) {
        parent::__construct(
            $id,
            $name,
            $queue,
            $number,
            $connectionName,
            $transaction,
            $command,
            $policy,
            $rawBody,
        );
    }

    // Get the underlying Redis queue instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getRedisQueue(): \Illuminate\Queue\RedisQueue {
        return $this->redis;
    }

    // Get the reserved job: the claimed delivery and its reservation token.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getReservedJob(): \Hacklar\QueueJob {
        return $this->reserved;
    }
}
