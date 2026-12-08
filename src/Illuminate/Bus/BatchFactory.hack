namespace Illuminate\Bus;

/**
 * Laravel's batch factory. The queue factory is the bus dispatcher's queue
 * resolver, which opens a job queue for a connection and queue name.
 */
final class BatchFactory {
    // Create a new batch factory instance.
    public function __construct(protected QueueResolver $queue) {}

    // Create a new batch instance.
    public function make(
        BatchRepository $repository,
        string $id,
        string $name,
        int $totalJobs,
        int $pendingJobs,
        int $failedJobs,
        vec<string> $failedJobIds,
        dict<string, mixed> $options,
        \DateTimeImmutable $createdAt,
        ?\DateTimeImmutable $cancelledAt,
        ?\DateTimeImmutable $finishedAt,
    ): Batch {
        return new Batch(
            $this->queue,
            $repository,
            $id,
            $name,
            $totalJobs,
            $pendingJobs,
            $failedJobs,
            $failedJobIds,
            $options,
            $createdAt,
            $cancelledAt,
            $finishedAt,
        );
    }
}
