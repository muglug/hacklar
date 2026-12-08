namespace HackCompat\Queue;

use namespace HH\Lib\Vec;

// Turns job middleware objects into JobQueue middleware closures.
abstract final class Middleware {
    public static function wrap(
        JobMiddleware ...$middleware
    ): vec<\Hacklar\JobAttemptMiddleware> {
        return Vec\map(
            $middleware,
            $layer ==> (
                \Illuminate\Queue\Jobs\Job $job,
                string $payload,
                \Hacklar\ManagedJobHandler $next,
            ) ==> $layer->handle($job, $payload, $next),
        );
    }
}
