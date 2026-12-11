namespace Illuminate\Bus;

use namespace HH\Lib\Math;
use type HackCompat\Bus\DebouncedJob;
use type Illuminate\Contracts\Cache\Repository as Cache;
use type Illuminate\Support\Str;

// The owner token a debounce acquisition stores.
type DebounceAcquisition = shape('owner' => string, 'maxWaitExceeded' => bool);

/**
 * Laravel's debounce lock manager. It takes a HackCompat\Bus\DebouncedJob
 * descriptor where Laravel duck-types the job object and reads its
 * DebounceFor attribute, and the cache key hashes the job's display name
 * with md5, since HHVM has no xxh128. Cache access is asynchronous.
 */
final class DebounceLock {
    // Create a new debounce lock manager instance.
    public function __construct(protected Cache $cache) {}

    /**
     * Store a debounce owner token for the given job. Overwrites any
     * existing token, implementing last-writer-wins semantics.
     */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public async function acquire(
        DebouncedJob $job,
        ?int $debounceFor = null,
        ?int $maxWait = null,
    ): Awaitable<DebounceAcquisition> {
        $cache = $this->resolveCache($job);

        $ttl = Math\maxva(
            ($debounceFor ?? $this->getDebounceDelay($job) ?? 0) * 10,
            300,
        );

        $key = self::getKey($job);
        $owner = Str::random(40);
        await $cache->put($key, $owner, $ttl);

        return shape(
            'owner' => $owner,
            'maxWaitExceeded' => await $this->maxWaitExceeded(
                $cache,
                $key,
                $ttl,
                $maxWait ?? $this->getMaxDebounceWait($job),
            ),
        );
    }

    // Determine if the maximum debounce wait time has been exceeded.
    protected async function maxWaitExceeded(
        Cache $cache,
        string $key,
        int $ttl,
        ?int $maxWait,
    ): Awaitable<bool> {
        if ($maxWait is null) return false;

        $timestampKey = $key.':first_dispatched_at';

        $firstDispatchedAt = await $cache->get($timestampKey);

        if ($firstDispatchedAt is null) {
            await $cache->put($timestampKey, \time(), $ttl);

            return false;
        }

        $elapsed = \time() - \Hacklar\Value::integer($firstDispatchedAt);

        if ($elapsed >= $maxWait) {
            await $cache->forget($timestampKey);

            return true;
        }

        return false;
    }

    // Get the current owner for the given job.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function getCurrentOwner(
        DebouncedJob $job,
    ): Awaitable<?string> {
        $owner = await $this->resolveCache($job)->get(self::getKey($job));
        return $owner is string ? $owner : null;
    }

    // Remove the debounce token for the given job.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function release(
        DebouncedJob $job,
        string $owner = '',
    ): Awaitable<void> {
        $key = self::getKey($job);

        $cache = $this->resolveCache($job);

        if ($owner !== '') {
            $current = await $cache->get($key);
            if ($current !== $owner) return;
        }

        await $cache->forget($key);
        await $cache->forget($key.':first_dispatched_at');
    }

    // Remove the maximum wait timestamp for the given job.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function releaseMaxWait(DebouncedJob $job): Awaitable<void> {
        await $this->resolveCache($job)
            ->forget(self::getKey($job).':first_dispatched_at');
    }

    // Get the debounce delay for the given job.
    public function getDebounceDelay(DebouncedJob $job): ?int {
        return $job->debounceFor;
    }

    // Get the maximum debounce wait time for the given job.
    public function getMaxDebounceWait(DebouncedJob $job): ?int {
        return $job->maxWait;
    }

    // Generate the cache key for the given job.
    // The job's class unless it has a display name, which is hashed with
    // md5 (HHVM has no xxh128), as UniqueLock::getKey does.
    public static function getKey(DebouncedJob $job): string {
        $displayName = $job->displayName;
        $jobName = $displayName is nonnull ? \md5($displayName) : $job->job;
        return 'laravel_debounced_job:'.$jobName.':'.$job->debounceId;
    }

    // Resolve the cache store for the given job.
    protected function resolveCache(DebouncedJob $job): Cache {
        return $job->debounceVia ?? $this->cache;
    }
}
