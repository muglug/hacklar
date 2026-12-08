namespace Illuminate\Foundation\Queue;

use type HackCompat\Bus\UniqueJob;
use type Illuminate\Bus\UniqueLock;
use type Illuminate\Support\Facades\Context;

/**
 * Laravel's InteractsWithUniqueJobs: records a unique job's lock in the
 * hidden log context while it is dispatched, so the queue can release it.
 * Laravel checks the job for ShouldBeUnique and duck-types uniqueVia();
 * here the job is the HackCompat\Bus\UniqueJob descriptor UniqueLock
 * takes, and the store is its uniqueVia repository's name, else null
 * (the default store), where Laravel reads cache.default.
 */
/* HAKANA_IGNORE[UnusedTrait] Laravel API. */
trait InteractsWithUniqueJobs {
    // Store unique job information in the context in case we can't resolve the job on the queue side.
    public function addUniqueJobInformationToContext(UniqueJob $job): void {
        Context::addHidden(
            'laravel_unique_job_cache_store',
            $this->getUniqueJobCacheStore($job),
        );
        Context::addHidden('laravel_unique_job_key', UniqueLock::getKey($job));
        Context::addHidden(
            'laravel_unique_job_lock_owner',
            $job->uniqueLockOwner,
        );
    }

    // Remove the unique job information from the context.
    public function removeUniqueJobInformationFromContext(
        UniqueJob $job,
    ): void {
        $_ = $job;
        Context::forgetHidden('laravel_unique_job_cache_store');
        Context::forgetHidden('laravel_unique_job_key');
        Context::forgetHidden('laravel_unique_job_lock_owner');
    }

    // Determine the cache store used by the unique job to acquire locks.
    protected function getUniqueJobCacheStore(UniqueJob $job): ?string {
        return $job->uniqueVia?->getName();
    }
}
