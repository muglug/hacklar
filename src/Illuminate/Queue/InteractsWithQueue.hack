namespace Illuminate\Queue;

use type Illuminate\Support\TimeDelay;

use type Illuminate\Contracts\Queue\Job as JobContract;
use type Illuminate\Queue\Jobs\FakeJob;

// A failure: an exception, or a message for a ManuallyFailedException.
case type QueueFailure = string | \Throwable;

/**
 * Laravel's InteractsWithQueue trait, for a class that handles a queued
 * job: setJob() gives it the job the queue passes to its handler, and it
 * releases, deletes or fails that job. fail() takes a message or an
 * exception, release() seconds or a DateTime/DateInterval. The fake
 * assertions fail an invariant where Laravel uses PHPUnit's assertions.
 */
trait InteractsWithQueue {
    use \Illuminate\Support\InteractsWithTime;

    // The underlying queue job instance.
    public ?JobContract $job = null;

    // Get the number of times the job has been attempted.
    public function attempts(): int {
        return $this->job?->attempts() ?? 1;
    }

    // Delete the job from the queue.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function delete(): void {
        $this->job?->delete();
    }

    // Fail the job from the queue.
    public function fail(?QueueFailure $exception = null): void {
        if ($exception is string)
            $exception = new ManuallyFailedException($exception);
        $this->job?->fail($exception);
    }

    // Release the job back into the queue after (n) seconds.
    public function release(TimeDelay $delay = 0): void {
        $seconds = $delay is int ? $delay : $this->secondsUntil($delay);
        $this->job?->release($seconds);
    }

    // Release the job back into the queue after the job's next backoff delay.
    public function releaseUsingBackoff(): void {
        $job = $this->job;
        if ($job is null) return;
        $backoff = $job is Jobs\Job ? $job->backoff() : null;
        if ($backoff is null) {
            $this->release();
            return;
        }
        $delays = \HH\Lib\Str\split($backoff, ',');
        $delay = $delays[$this->attempts() - 1] ?? \HH\Lib\C\lastx($delays);
        $this->release((int)$delay);
    }

    // Indicate that queue interactions like fail, delete, and release should be faked.
    public function withFakeQueueInteractions(): this {
        $this->job = new FakeJob();
        return $this;
    }

    // Assert that the job was deleted from the queue.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertDeleted(): this {
        invariant(
            $this->fakeJob()->isDeleted(),
            'Job was expected to be deleted, but was not.',
        );
        return $this;
    }

    // Assert that the job was not deleted from the queue.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertNotDeleted(): this {
        invariant(
            !$this->fakeJob()->isDeleted(),
            'Job was unexpectedly deleted.',
        );
        return $this;
    }

    // Assert that the job was manually failed.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertFailed(): this {
        invariant(
            $this->fakeJob()->hasFailed(),
            'Job was expected to be manually failed, but was not.',
        );
        return $this;
    }

    /**
     * Assert that the job was manually failed with a specific exception: an
     * exception class, an exception with the same class, code and message,
     * or a message for a ManuallyFailedException.
     */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertFailedWith(QueueFailure $exception): this {
        $this->assertFailed();
        $failed = $this->fakeJob()->failedWith;
        $actual = $failed is null ? 'null' : \get_class($failed);
        if ($exception is string && \class_exists($exception)) {
            invariant(
                $failed is nonnull && \is_a($failed, $exception),
                'Expected job to be manually failed with [%s] but job failed with [%s].',
                $exception,
                $actual,
            );
            return $this;
        }
        if ($exception is string)
            $exception = new ManuallyFailedException($exception);
        $expected = \get_class($exception);
        invariant(
            $failed is nonnull && \is_a($failed, $expected),
            'Expected job to be manually failed with [%s] but job failed with [%s].',
            $expected,
            $actual,
        );
        invariant(
            $exception->getCode() === $failed->getCode(),
            'Expected exception code [%s] but job failed with exception code [%s].',
            (string)$exception->getCode(),
            (string)$failed->getCode(),
        );
        invariant(
            $exception->getMessage() === $failed->getMessage(),
            'Expected exception message [%s] but job failed with exception message [%s].',
            $exception->getMessage(),
            $failed->getMessage(),
        );
        return $this;
    }

    // Assert that the job was not manually failed.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function assertNotFailed(): this {
        invariant(
            !$this->fakeJob()->hasFailed(),
            'Job was unexpectedly failed manually.',
        );
        return $this;
    }

    // Assert that the job was released back onto the queue, after $delay
    // seconds or a DateTime/DateInterval when one is given.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertReleased(?TimeDelay $delay = null): this {
        $job = $this->fakeJob();
        invariant(
            $job->isReleased(),
            'Job was expected to be released, but was not.',
        );
        if ($delay is nonnull) {
            $seconds = $delay is int ? $delay : $this->secondsUntil($delay);
            invariant(
                $seconds === $job->releaseDelay,
                'Expected job to be released with delay of [%d] seconds, but was released with delay of [%d] seconds.',
                $seconds,
                $job->releaseDelay ?? 0,
            );
        }
        return $this;
    }

    // Assert that the job was not released back onto the queue.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function assertNotReleased(): this {
        invariant(
            !$this->fakeJob()->isReleased(),
            'Job was unexpectedly released.',
        );
        return $this;
    }

    // Ensure that queue interactions have been faked.
    private function fakeJob(): FakeJob {
        $job = $this->job;
        if (!($job is FakeJob))
            throw new \RuntimeException(
                'Queue interactions have not been faked.',
            );
        return $job;
    }

    // Set the base queue job instance.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setJob(JobContract $job): this {
        $this->job = $job;
        return $this;
    }
}
