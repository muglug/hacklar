namespace Illuminate\Bus;

use type HackCompat\Bus\UniqueJob;
use type Illuminate\Cache\Repository as Cache;
use type Illuminate\Contracts\Cache\LockProvider;

/**
 * Laravel's unique job lock manager. It takes a HackCompat\Bus\UniqueJob
 * descriptor where Laravel duck-types the job object. As in Laravel, the
 * lock key names the job's class unless it has a display name, which is
 * hashed (with md5, since HHVM has no xxh128).
 * Acquiring and releasing are asynchronous.
 */
final class UniqueLock {
    // Create a new unique lock manager instance.
    public function __construct(protected Cache $cache) {}

    // Attempt to acquire a lock for the given job.
    public async function acquire(UniqueJob $job): Awaitable<bool> {
        $cache = $job->uniqueVia ?? $this->cache;

        $lock = $cache->lock(self::getKey($job), $job->uniqueFor);

        if (!await $lock->acquire()) return false;

        $store = $cache->getStore();
        if ($store is LockProvider) $job->uniqueLockOwner = $lock->owner();

        return true;
    }

    // Release the lock for the given job.
    public async function release(UniqueJob $job): Awaitable<void> {
        $cache = $job->uniqueVia ?? $this->cache;

        $owner = $job->uniqueLockOwner;

        if ($owner !== '') {
            $store = $cache->getStore();
            if ($store is LockProvider)
                await $cache->restoreLock(self::getKey($job), $owner)
                    ->release();

            return;
        }

        await $cache->lock(self::getKey($job))->forceRelease();
    }

    // Generate the lock key for the given job.
    public static function getKey(UniqueJob $job): string {
        $displayName = $job->displayName;
        $jobName = $displayName is nonnull ? \md5($displayName) : $job->job;
        return 'laravel_unique_job:'.$jobName.':'.$job->uniqueId;
    }
}
