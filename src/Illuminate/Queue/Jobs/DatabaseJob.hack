namespace Illuminate\Queue\Jobs;

/**
 * A job claimed from the built-in database queue (the lara_jobs table),
 * which Hacklar\JobQueue reserves and settles itself.
 */
final class DatabaseJob extends Job {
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
        protected ?\Hacklar\QueueJob $job = null,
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

    // Get the database job record. The reservation lasts until available_at.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getJobRecord(): DatabaseJobRecord {
        $job = $this->job;
        return new DatabaseJobRecord(shape(
            'id' => $this->id,
            'queue' => $this->queue,
            'payload' => $this->rawBody,
            'attempts' => $this->number,
            'reserved_at' => null,
            'available_at' => $job is null ? null : (int)$job['token'],
            'created_at' => $job['queued_at'] ?? null,
        ));
    }
}
