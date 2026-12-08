namespace Illuminate\Support\Testing\Fakes;

use namespace HH\Lib\C;
use type Illuminate\Bus\{Batch, BatchJob, UpdatedBatchJobCounts};

/**
 * Laravel's fake batch: records added jobs, cancellation and deletion in
 * memory. Laravel's fake skips Batch's constructor; Hack initializes the
 * parent with a queue resolver that refuses to open a queue and an
 * in-memory BatchRepositoryFake, neither of which the fake uses.
 */
final class BatchFake extends Batch {
    public vec<BatchJob> $added = vec[];

    public bool $deleted = false;

    public function __construct(
        string $id,
        string $name,
        int $totalJobs,
        int $pendingJobs,
        int $failedJobs,
        vec<string> $failedJobIds,
        dict<string, mixed> $options,
        \DateTimeImmutable $createdAt,
        ?\DateTimeImmutable $cancelledAt = null,
        ?\DateTimeImmutable $finishedAt = null,
    ) {
        parent::__construct(
            (?string $_connection, ?string $_queue): \Hacklar\JobQueue ==> {
                invariant_violation('A fake batch does not push jobs');
            },
            new BatchRepositoryFake(),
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

    <<__Override>>
    public async function fresh(): Awaitable<?Batch> {
        return $this;
    }

    <<__Override>>
    public async function add(vec<BatchJob> $jobs): Awaitable<?Batch> {
        foreach ($jobs as $job)
            $this->added[] = $job;

        $this->totalJobs += C\count($jobs);

        return $this;
    }

    <<__Override>>
    public async function recordSuccessfulJob(
        string $_jobId,
    ): Awaitable<void> {}

    <<__Override>>
    public async function decrementPendingJobs(
        string $_jobId,
    ): Awaitable<UpdatedBatchJobCounts> {
        return new UpdatedBatchJobCounts();
    }

    <<__Override>>
    public async function recordFailedJob(
        string $_jobId,
        \Throwable $_e,
    ): Awaitable<void> {}

    <<__Override>>
    public async function incrementFailedJobs(
        string $_jobId,
    ): Awaitable<UpdatedBatchJobCounts> {
        return new UpdatedBatchJobCounts();
    }

    <<__Override>>
    public async function cancel(
        ?\Throwable $_exception = null,
    ): Awaitable<void> {
        $this->cancelledAt = new \DateTimeImmutable();
    }

    <<__Override>>
    public async function delete(): Awaitable<void> {
        $this->deleted = true;
    }

    public function deleted(): bool {
        return $this->deleted;
    }
}
