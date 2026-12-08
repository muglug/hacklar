namespace Illuminate\Routing\Middleware;

use type Illuminate\Cache\RateLimiter;
use type Illuminate\Cache\RateLimiting\Limit;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Redis\Limiters\DurationLimiter;
use type Illuminate\Redis\RedisManager;

final class ThrottleRequestsWithRedis extends ThrottleRequests {
    public function __construct(
        RateLimiter $limiter,
        private RedisManager $redis,
    ) {
        parent::__construct($limiter);
    }

    <<__Override>>
    protected async function handleRequest(
        Request $request,
        \HackCompat\Handler $next,
        vec<Limit> $limits,
    ): Awaitable<Response> {
        $redis = $this->getRedisConnection();
        $windows = vec[];
        foreach ($limits as $limit) {
            $window = new DurationLimiter(
                $redis,
                (string)$limit->key,
                $limit->maxAttempts,
                $limit->decaySeconds,
            );
            if ($limit->afterCallback is null) {
                $allowed = await $window->acquire();
            } else {
                $allowed = !(await $window->tooManyAttempts());
            }
            if (!$allowed) {
                throw $this->buildException(
                    $request,
                    $limit->maxAttempts,
                    $limit->responseCallback,
                    $window->retryAfter(),
                    $window->decaysAt,
                );
            }
            $windows[] = $window;
        }

        $response = await $next($request);
        foreach ($limits as $index => $limit) {
            $window = $windows[$index];
            $after = $limit->afterCallback;
            if ($after is nonnull && $after($response))
                await $window->acquire();
            $this->addHeaders(
                $response,
                $limit->maxAttempts,
                $window->remaining,
            );
        }
        return $response;
    }

    protected function getRedisConnection(
    ): \Illuminate\Redis\Connections\Connection {
        return $this->redis->connection();
    }
}
