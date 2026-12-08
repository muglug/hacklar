namespace Hacklar\Test\Laravel\Integration\Queue;

use type HH\Lib\Ref;
use type HackCompat\Queue\{JobMiddleware, Middleware};
use type Illuminate\Cache\{ArrayStore, RateLimiter, Repository};
use type Illuminate\Container\Container;
use type Illuminate\Queue\Jobs\Job;

/**
 * Shared setup for the job middleware tests. Laravel's tests serialize a
 * job class whose middleware() lists the middleware and run it through
 * CallQueuedHandler with a FakeJob; Hack jobs are registered handlers, so
 * these run the middleware, wrapped as JobQueue middleware, around a
 * handler that records that it ran and may throw, over the given job.
 */
abstract final class QueueMiddlewareFixture {
    // A fresh container whose cache repository and rate limiter share an
    // array store, as the integration tests' application provides; a
    // frozen clock stands in for Carbon's test time.
    public static function container(
        ?\Hacklar\Clock $clock = null,
    ): RateLimiter {
        $container = new Container();
        Container::setInstance($container);
        $cache = new Repository(new ArrayStore(false, $clock));
        $limiter = new RateLimiter($cache, $clock);
        $container->instance<Repository>($cache);
        $container->instance<RateLimiter>($limiter);
        return $limiter;
    }

    // Runs the middleware around the handler over the job, returning
    // whether the handler ran; the handler throws $throws when given.
    public static async function call(
        Job $job,
        vec<JobMiddleware> $middleware,
        ?\Throwable $throws = null,
    ): Awaitable<bool> {
        $handled = new Ref(false);
        $next = async (Job $_job, string $_payload) ==> {
            $handled->value = true;
            if ($throws is nonnull) throw $throws;
        };
        $layers = Middleware::wrap(...$middleware);
        for ($i = \HH\Lib\C\count($layers) - 1; $i >= 0; $i--) {
            $layer = $layers[$i];
            $inner = $next;
            $next = (Job $job, string $payload) ==>
                $layer($job, $payload, $inner);
        }
        await $next($job, 'payload');
        return $handled->value;
    }
}
