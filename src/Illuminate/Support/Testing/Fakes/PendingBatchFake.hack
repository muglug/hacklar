namespace Illuminate\Support\Testing\Fakes;

use namespace HH\Lib\C;
use type Hacklar\QueuedCommand;
use type Illuminate\Bus\{Batch, BatchJob};

// What hasJobs() compares a batched job with: its job name, or a truth
// test on the job.
case type ExpectedBatchJob = string | (function(BatchJob): bool);

/**
 * Laravel's pending batch for BusFake: dispatching records the batch on
 * the fake and stores it in the fake's batch repository. hasJobs() matches
 * a job by its name (QueuedCommand's job name; a nested chain matches a
 * vec of names) or a truth test, where Laravel matches class names, closures
 * typed by their parameter, or serialized jobs.
 */
final class PendingBatchFake extends \Illuminate\Bus\PendingBatch {
    public function __construct(protected BusFake $bus, vec<BatchJob> $jobs) {
        parent::__construct(new \Illuminate\Container\Container(), $jobs);
    }

    <<__Override>>
    public async function dispatch(): Awaitable<Batch> {
        return await $this->bus->recordPendingBatch($this);
    }

    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public async function dispatchAfterResponse(): Awaitable<Batch> {
        return await $this->bus->recordPendingBatch($this);
    }

    // Whether the batch has the given jobs, in order.
    public function hasJobs(vec<ExpectedBatchJob> $expectedJobs): bool {
        if (C\count($this->jobs) !== C\count($expectedJobs)) return false;
        foreach ($expectedJobs as $index => $expected) {
            $job = $this->jobs[$index];
            if ($expected is string) {
                if ($expected !== self::jobName($job)) return false;
            } else if (!$expected($job)) {
                return false;
            }
        }
        return true;
    }

    // The job name of a batched job; a nested chain is named by its first job.
    public static function jobName(BatchJob $job): string {
        if ($job is QueuedCommand) return $job->entry['name'];
        if ($job is vec<_>) {
            $first = C\first($job);
            return $first is QueuedCommand ? $first->entry['name'] : '';
        }
        return \get_class($job);
    }
}
