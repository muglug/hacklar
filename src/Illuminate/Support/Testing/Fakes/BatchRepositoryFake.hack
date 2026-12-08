namespace Illuminate\Support\Testing\Fakes;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Bus\{
    Batch,
    BatchRepository,
    PendingBatch,
    UpdatedBatchJobCounts,
};

// Laravel's in-memory batch repository for tests, holding fake batches.
final class BatchRepositoryFake implements BatchRepository {
    protected dict<string, BatchFake> $batches = dict[];

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function get(
        int $_limit,
        ?string $_before,
    ): Awaitable<vec<Batch>> {
        return Vec\map($this->batches, $batch ==> $batch);
    }

    public async function find(string $batchId): Awaitable<?Batch> {
        return $this->batches[$batchId] ?? null;
    }

    public async function store(PendingBatch $batch): Awaitable<Batch> {
        $id = \Illuminate\Support\Str::orderedUuid();

        $this->batches[$id] = new BatchFake(
            $id,
            $batch->name,
            C\count($batch->jobs),
            C\count($batch->jobs),
            0,
            vec[],
            $batch->options,
            new \DateTimeImmutable(),
            null,
            null,
        );

        return $this->batches[$id];
    }

    public async function incrementTotalJobs(
        string $_batchId,
        int $_amount,
    ): Awaitable<void> {}

    public async function decrementPendingJobs(
        string $_batchId,
        string $_jobId,
    ): Awaitable<UpdatedBatchJobCounts> {
        return new UpdatedBatchJobCounts();
    }

    public async function incrementFailedJobs(
        string $_batchId,
        string $_jobId,
    ): Awaitable<UpdatedBatchJobCounts> {
        return new UpdatedBatchJobCounts();
    }

    public async function markAsFinished(string $batchId): Awaitable<void> {
        $batch = $this->batches[$batchId] ?? null;
        if ($batch is nonnull) $batch->finishedAt = new \DateTimeImmutable();
    }

    public async function cancel(string $batchId): Awaitable<void> {
        $batch = $this->batches[$batchId] ?? null;
        if ($batch is nonnull) await $batch->cancel();
    }

    public async function delete(string $batchId): Awaitable<void> {
        unset($this->batches[$batchId]);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function transaction<T>(
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        return $callback();
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function rollBack(): Awaitable<void> {}
}
