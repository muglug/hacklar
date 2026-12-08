namespace Hacklar;

abstract final class JobLocks {
    public static function withoutOverlapping(
        \Illuminate\Contracts\Cache\LockProvider $backend,
        (function(string): string) $key,
        int $expires,
        ?int $releaseAfter = null,
    ): \Hacklar\JobAttemptMiddleware {
        invariant(
            $expires > 0 && ($releaseAfter is null || $releaseAfter >= 0),
            'Invalid overlap lock duration',
        );
        return async (
            \Hacklar\JobAttempt $attempt,
            string $payload,
            \Hacklar\ManagedJobHandler $next,
        ) ==> {
            $lock = $backend->lock('job:'.$key($payload), $expires);
            if (!await $lock->acquire()) $lock = null;
            if ($lock is null) {
                if ($releaseAfter is null) throw new \Hacklar\DeleteJob();
                throw new \Hacklar\ReleaseJob($releaseAfter);
            }
            try {
                await $next($attempt, $payload);
            } finally {
                await $lock->release();
            }
        };
    }
}
