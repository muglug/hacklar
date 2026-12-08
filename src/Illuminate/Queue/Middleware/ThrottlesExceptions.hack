namespace Illuminate\Queue\Middleware;

use namespace HH\Lib\C;
use type Illuminate\Cache\RateLimiter;
use type Illuminate\Container\Container;

type ThrottlesExceptionsCallback = (function(\Throwable): bool);

/**
 * Releases a job that keeps throwing, backing off once it has thrown
 * maxAttempts times within decaySeconds, with the container's
 * RateLimiter. Hack differences: the when() and report() callbacks take
 * only the exception (Laravel also passes the limiter), backoff() takes
 * minutes or a closure through backoffUsing(), deleteWhen() and
 * failWhen() take an exception class or, through their Using variants, a
 * closure, and the default key hashes the job name with md5 where Laravel
 * uses xxh128, which HHVM lacks. report() logs through the reporter set
 * with reportUsing(), since there is no global report() helper.
 */
<<__Sealed(ThrottlesExceptionsWithRedis::class)>>
class ThrottlesExceptions implements \HackCompat\Queue\JobMiddleware {
    // The developer specified key that the rate limiter should use.
    protected string $key = '';

    // Indicates whether the throttle key should use the job's UUID.
    protected bool $byJob = false;

    // The number of minutes to wait before retrying the job after an exception.
    protected int $retryAfterMinutes = 0;

    protected ?(function(\Throwable): int) $retryAfterCallback = null;

    // The callback that determines if the exception should be reported.
    protected ?ThrottlesExceptionsCallback $reportCallback = null;

    protected ?(function(\Throwable): void) $reporter = null;

    // The callback that determines if rate limiting should apply.
    protected ?ThrottlesExceptionsCallback $whenCallback = null;

    // The callbacks that determine if the job should be deleted.
    protected vec<ThrottlesExceptionsCallback> $deleteWhenCallbacks = vec[];

    // The callbacks that determine if the job should be failed.
    protected vec<ThrottlesExceptionsCallback> $failWhenCallbacks = vec[];

    // The prefix of the rate limiter key.
    protected string $prefix = 'laravel_throttles_exceptions:';

    public function __construct(
        protected int $maxAttempts = 10,
        protected int $decaySeconds = 600,
    ) {}

    // Process the job.
    public async function handle(
        \Illuminate\Queue\Jobs\Job $job,
        string $payload,
        \Hacklar\ManagedJobHandler $next,
    ): Awaitable<void> {
        $limiter = Container::getInstance()->make<RateLimiter>();
        $jobKey = $this->getKey($job);
        if (await $limiter->tooManyAttempts($jobKey, $this->maxAttempts)) {
            $job->release((await $limiter->availableIn($jobKey)) + 3);
            return;
        }
        try {
            await $next($job, $payload);
            await $limiter->clear($jobKey);
        } catch (\Throwable $throwable) {
            if (!$this->handlesException($throwable, $job)) return;
            await $limiter->hit($jobKey, $this->decaySeconds);
            $job->release(
                $this->getTimeUntilNextRetryAfterException($throwable),
            );
        }
    }

    // Applies when(), report(), deleteWhen() and failWhen() to an exception:
    // rethrows it, deletes or fails the job, or returns true to release it.
    protected function handlesException(
        \Throwable $throwable,
        \Illuminate\Queue\Jobs\Job $job,
    ): bool {
        $when = $this->whenCallback;
        if ($when is nonnull && !$when($throwable)) throw $throwable;
        $report = $this->reportCallback;
        $reporter = $this->reporter;
        if ($report is nonnull && $reporter is nonnull && $report($throwable))
            $reporter($throwable);
        if ($this->shouldDelete($throwable)) {
            $job->delete();
            return false;
        }
        if ($this->shouldFail($throwable)) {
            $job->fail($throwable);
            return false;
        }
        return true;
    }

    // Specify a callback that should determine if rate limiting behavior should apply.
    public function when(ThrottlesExceptionsCallback $callback): this {
        $this->whenCallback = $callback;
        return $this;
    }

    // Add an exception class that should cause the job to be deleted.
    public function deleteWhen(classname<\Throwable> $exception): this {
        return $this->deleteWhenUsing($e ==> \is_a($e, $exception));
    }

    // Add a callback that should determine if the job should be deleted.
    private function deleteWhenUsing(
        ThrottlesExceptionsCallback $callback,
    ): this {
        $this->deleteWhenCallbacks[] = $callback;
        return $this;
    }

    // Add an exception class that should cause the job to fail.
    public function failWhen(classname<\Throwable> $exception): this {
        return $this->failWhenUsing($e ==> \is_a($e, $exception));
    }

    // Add a callback that should determine if the job should fail.
    private function failWhenUsing(
        ThrottlesExceptionsCallback $callback,
    ): this {
        $this->failWhenCallbacks[] = $callback;
        return $this;
    }

    // Run the skip / delete callbacks to determine if the job should be deleted for the given exception.
    protected function shouldDelete(\Throwable $throwable): bool {
        return C\any(
            $this->deleteWhenCallbacks,
            $callback ==> $callback($throwable),
        );
    }

    // Run the fail callbacks to determine if the job should fail for the given exception.
    protected function shouldFail(\Throwable $throwable): bool {
        return C\any(
            $this->failWhenCallbacks,
            $callback ==> $callback($throwable),
        );
    }

    // Set the prefix of the rate limiter key.
    public function withPrefix(string $prefix): this {
        $this->prefix = $prefix;
        return $this;
    }

    // Specify the number of minutes a job should be delayed when it is released (before it has reached its max exceptions).
    public function backoff(int $backoff): this {
        $this->retryAfterMinutes = $backoff;
        $this->retryAfterCallback = null;
        return $this;
    }

    // Compute the backoff in minutes from the exception.
    public function backoffUsing((function(\Throwable): int) $backoff): this {
        $this->retryAfterCallback = $backoff;
        return $this;
    }

    // Get the number of seconds that should elapse before the job is retried.
    protected function getTimeUntilNextRetryAfterException(
        \Throwable $throwable,
    ): int {
        $callback = $this->retryAfterCallback;
        $backoff = $callback is null
            ? $this->retryAfterMinutes
            : $callback($throwable);
        return $backoff * 60;
    }

    // Get the cache key associated for the rate limiter.
    protected function getKey(\Illuminate\Queue\Jobs\Job $job): string {
        if ($this->key !== '') return $this->prefix.$this->key;
        if ($this->byJob) return $this->prefix.($job->uuid() ?? '');
        return $this->prefix.\md5($job->resolveName());
    }

    // Set the value that the rate limiter should be keyed by.
    public function by(string $key): this {
        $this->key = $key;
        return $this;
    }

    // Indicate that the throttle key should use the job's UUID.
    public function byJob(): this {
        $this->byJob = true;
        return $this;
    }

    // Report exceptions and optionally specify a callback that determines if the exception should be reported.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function report(
        ?ThrottlesExceptionsCallback $callback = null,
    ): this {
        $this->reportCallback = $callback ?? ($_ ==> true);
        return $this;
    }

    // The reporter report() passes exceptions to.
    public function reportUsing((function(\Throwable): void) $reporter): this {
        $this->reporter = $reporter;
        return $this;
    }
}
