namespace Illuminate\Queue\Jobs;

/**
 * A job that records the queue interactions of a job under test, for
 * InteractsWithQueue::withFakeQueueInteractions().
 */
final class FakeJob extends Job {
    // The attempt number the fake reports.
    public int $attempts = 1;

    public function __construct() {
        parent::__construct('', '', 'default', 1, 'sync');
    }

    // Get the number of times the job has been attempted.
    <<__Override>>
    public function attempts(): int {
        return $this->attempts;
    }

    // Delete the job, call the "failed" method, and raise the failed job event.
    <<__Override>>
    public function fail(?\Throwable $exception = null): void {
        $this->markAsFailed();
        $this->failedWith = $exception;
    }
}
