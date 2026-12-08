namespace Illuminate\Queue\Middleware;

type FailOnExceptionCallback = (function(
    \Throwable,
    \Illuminate\Queue\Jobs\Job,
): bool);

/**
 * Fails the job, without further retries, when it throws a matching
 * exception. Laravel takes a closure or an array of exception classes;
 * here the constructor takes the closure and forExceptions() the classes.
 */
final class FailOnException implements \HackCompat\Queue\JobMiddleware {
    public function __construct(protected FailOnExceptionCallback $callback) {}

    // Fail the job on any of the given exception classes.
    public static function forExceptions(
        vec<classname<\Throwable>> $exceptions,
    ): FailOnException {
        return new self(self::failForExceptions($exceptions));
    }

    // Indicate that the job should fail if it encounters the given exceptions.
    protected static function failForExceptions(
        vec<classname<\Throwable>> $exceptions,
    ): FailOnExceptionCallback {
        return ($throwable, $_job) ==> {
            $class = \get_class($throwable);
            foreach ($exceptions as $exception) {
                if (
                    $class === $exception || \is_subclass_of($class, $exception)
                )
                    return true;
            }
            return false;
        };
    }

    // Mark the job as failed if an exception is thrown that passes a truth-test callback.
    public async function handle(
        \Illuminate\Queue\Jobs\Job $job,
        string $payload,
        \Hacklar\ManagedJobHandler $next,
    ): Awaitable<void> {
        try {
            await $next($job, $payload);
        } catch (\Throwable $e) {
            if (($this->callback)($e, $job)) $job->fail($e);
            throw $e;
        }
    }
}
