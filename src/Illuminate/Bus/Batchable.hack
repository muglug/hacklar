namespace Illuminate\Bus;

use type Illuminate\Container\Container;
use type Illuminate\Support\Testing\Fakes\BatchFake;

/**
 * Laravel's Batchable trait. batch() reads the repository, so it and
 * batching() return awaitables. batch() returns null when no repository is
 * bound in the container, where Laravel's container would throw.
 */
trait Batchable {
    // The batch ID (if applicable).
    public ?string $batchId = null;

    // The fake batch, if applicable.
    private ?BatchFake $fakeBatch = null;

    // Get the batch instance for the job, if applicable.
    public async function batch(): Awaitable<?Batch> {
        $fake = $this->fakeBatch;
        if ($fake is nonnull) return $fake;

        $id = $this->batchId;
        if ($id is null || $id === '') return null;
        $container = Container::getInstance();
        if (!$container->bound<BatchRepository>()) return null;
        return await $container->get<BatchRepository>()->find($id);
    }

    // Determine if the batch is still active and processing.
    public async function batching(): Awaitable<bool> {
        $batch = await $this->batch();
        return $batch is nonnull && !$batch->finished() && !$batch->cancelled();
    }

    // Set the batch ID on the job.
    public function withBatchId(string $batchId): this {
        $this->batchId = $batchId;
        return $this;
    }

    // Indicate that the job should use a fake batch.
    public function withFakeBatch(
        string $id = '',
        string $name = '',
        int $totalJobs = 0,
        int $pendingJobs = 0,
        int $failedJobs = 0,
        vec<string> $failedJobIds = vec[],
        dict<string, mixed> $options = dict[],
        ?\DateTimeImmutable $createdAt = null,
        ?\DateTimeImmutable $cancelledAt = null,
        ?\DateTimeImmutable $finishedAt = null,
    ): (this, BatchFake) {
        $fake = new BatchFake(
            $id === '' ? \Illuminate\Support\Str::uuid() : $id,
            $name,
            $totalJobs,
            $pendingJobs,
            $failedJobs,
            $failedJobIds,
            $options,
            $createdAt ?? new \DateTimeImmutable(),
            $cancelledAt,
            $finishedAt,
        );
        $this->fakeBatch = $fake;
        return tuple($this, $fake);
    }
}
