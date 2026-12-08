namespace Illuminate\Queue\Jobs;

// A job received from an SQS queue.
final class SqsJob extends Job {
    public function __construct(
        string $id,
        string $name,
        string $queue,
        int $number,
        string $connection,
        ?\Hacklar\Transaction $transaction,
        ?\Hacklar\QueuedCommand $command,
        ?\Hacklar\JobPolicy $policy,
        string $rawBody,
        protected \Illuminate\Queue\SqsQueue $sqs,
        protected \Hacklar\QueueJob $job,
    ) {
        parent::__construct(
            $id,
            $name,
            $queue,
            $number,
            $connection,
            $transaction,
            $command,
            $policy,
            $rawBody,
        );
    }

    // Get the underlying SQS queue.
    public function getSqs(): \Illuminate\Queue\SqsQueue {
        return $this->sqs;
    }

    // Get the received message: the delivery and its receipt handle.
    public function getSqsJob(): \Hacklar\QueueJob {
        return $this->job;
    }
}
