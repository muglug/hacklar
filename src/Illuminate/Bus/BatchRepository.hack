namespace Illuminate\Bus;

/**
 * Laravel's batch repository contract. Storage is asynchronous, so every
 * method returns an awaitable. transaction() takes an async callback;
 * rollBack() is kept for the contract, but transactions here are scoped to
 * their callback and roll back when it throws.
 */
interface BatchRepository {
    // Retrieve a list of batches.
    public function get(int $limit, ?string $before): Awaitable<vec<Batch>>;

    // Retrieve information about an existing batch.
    public function find(string $batchId): Awaitable<?Batch>;

    // Store a new pending batch.
    public function store(PendingBatch $batch): Awaitable<Batch>;

    // Increment the total number of jobs within the batch.
    public function incrementTotalJobs(
        string $batchId,
        int $amount,
    ): Awaitable<void>;

    // Decrement the total number of pending jobs for the batch.
    public function decrementPendingJobs(
        string $batchId,
        string $jobId,
    ): Awaitable<UpdatedBatchJobCounts>;

    // Increment the total number of failed jobs for the batch.
    public function incrementFailedJobs(
        string $batchId,
        string $jobId,
    ): Awaitable<UpdatedBatchJobCounts>;

    // Mark the batch that has the given ID as finished.
    public function markAsFinished(string $batchId): Awaitable<void>;

    // Cancel the batch that has the given ID.
    public function cancel(string $batchId): Awaitable<void>;

    // Delete the batch that has the given ID.
    public function delete(string $batchId): Awaitable<void>;

    // Execute the given callback within a storage specific transaction.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function transaction<T>(
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T>;

    // Rollback the last database transaction for the connection.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function rollBack(): Awaitable<void>;
}
