namespace Hacklar\Routing\Middleware;

use type Hacklar\Cache\RateLimiter;
use type Hacklar\Cache\RateLimiting\Limit;
use type Hacklar\Http\{Request, Response};
use type Hacklar\Redis\Limiters\DurationLimiter;
use type Hacklar\Redis\RedisManager;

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
        \Hacklar\Handler $next,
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

    private function getRedisConnection(): \Hacklar\Redis {
        return $this->redis->connection();
    }
}
