namespace Illuminate\Routing\Middleware;

use namespace HH\Lib\{C, Dict, Str};
use type Illuminate\Cache\{LimiterCallback, RateLimiter};
use type Illuminate\Cache\RateLimiting\{Limit, ResponseCallback, Unlimited};
use type Illuminate\Http\{Request, Response};
use type Illuminate\Http\Exceptions\{
    HttpResponseException,
    ThrottleRequestsException,
};
use type Illuminate\Routing\Exceptions\MissingRateLimiterException;

/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel also provides a Redis throttler. */
class ThrottleRequests {
    use \Illuminate\Support\InteractsWithTime;
    private static bool $shouldHashKeys = true;

    public function __construct(private RateLimiter $limiter) {}

    public function using(arraykey $name): \HackCompat\Middleware {
        return (Request $request, \HackCompat\Handler $next) ==>
            $this->handle($request, $next, (string)$name);
    }

    public function with(
        int $maxAttempts = 60,
        num $decayMinutes = 1,
        string $prefix = '',
    ): \HackCompat\Middleware {
        return (Request $request, \HackCompat\Handler $next) ==> $this->handle(
            $request,
            $next,
            $maxAttempts,
            $decayMinutes,
            $prefix,
        );
    }

    public function handle(
        Request $request,
        \HackCompat\Handler $next,
        arraykey $maxAttempts = 60,
        ?num $decayMinutes = null,
        string $prefix = '',
    ): Awaitable<Response> {
        if ($maxAttempts is string && $decayMinutes is null && $prefix === '') {
            $limiter = $this->limiter->limiter($maxAttempts);
            if ($limiter is nonnull) {
                return $this->handleRequestUsingNamedLimiter(
                    $request,
                    $next,
                    $maxAttempts,
                    $limiter,
                );
            }
        }

        $attempts = $this->resolveMaxAttempts($maxAttempts);
        $key = $prefix.$this->resolveRequestSignature($request);
        return $this->handleRequest($request, $next, vec[
            new Limit($key, $attempts, (int)(60 * ($decayMinutes ?? 1))),
        ]);
    }

    protected async function handleRequestUsingNamedLimiter(
        Request $request,
        \HackCompat\Handler $next,
        string $limiterName,
        LimiterCallback $limiter,
    ): Awaitable<Response> {
        $resolved = $limiter($request);
        if ($resolved is Response) return $resolved;
        if ($resolved is Unlimited || $resolved is null)
            return await $next($request);

        $configured = $resolved is Limit ? vec[$resolved] : $resolved;
        $limits = vec[];
        foreach ($configured as $limit) {
            $key = (string)$limit->key;
            $key = self::$shouldHashKeys
                ? (\hash('md5', $limiterName.$key) as string)
                : $limiterName.':'.$key;
            $requestLimit =
                new Limit($key, $limit->maxAttempts, $limit->decaySeconds);
            $requestLimit->afterCallback = $limit->afterCallback;
            $requestLimit->responseCallback = $limit->responseCallback;
            $limits[] = $requestLimit;
        }
        return await $this->handleRequest($request, $next, $limits);
    }

    protected async function handleRequest(
        Request $request,
        \HackCompat\Handler $next,
        vec<Limit> $limits,
    ): Awaitable<Response> {
        foreach ($limits as $limit) {
            $key = (string)$limit->key;
            if (
                await $this->limiter->tooManyAttempts($key, $limit->maxAttempts)
            ) {
                $retryAfter = await $this->getTimeUntilNextRetry($key);
                throw $this->buildException(
                    $request,
                    $limit->maxAttempts,
                    $limit->responseCallback,
                    $retryAfter,
                );
            }
        }

        foreach ($limits as $limit) {
            if ($limit->afterCallback is null) {
                await $this->limiter
                    ->hit((string)$limit->key, $limit->decaySeconds);
            }
        }

        $response = await $next($request);
        foreach ($limits as $limit) {
            $key = (string)$limit->key;
            $after = $limit->afterCallback;
            if ($after is nonnull && $after($response)) {
                await $this->limiter->hit($key, $limit->decaySeconds);
            }
            $remaining = await $this->calculateRemainingAttempts(
                $key,
                $limit->maxAttempts,
            );
            $this->addHeaders($response, $limit->maxAttempts, $remaining);
        }
        return $response;
    }

    protected async function calculateRemainingAttempts(
        string $key,
        int $maxAttempts,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?int $retryAfter = null,
    ): Awaitable<int> {
        if ($retryAfter is nonnull) return 0;
        return await $this->limiter->retriesLeft($key, $maxAttempts);
    }

    protected function getTimeUntilNextRetry(string $key): Awaitable<int> {
        return $this->limiter->availableIn($key);
    }

    protected function resolveMaxAttempts(arraykey $maxAttempts): int {
        if (!\is_numeric($maxAttempts)) {
            throw MissingRateLimiterException::forLimiter((string)$maxAttempts);
        }
        return (int)$maxAttempts;
    }

    protected function resolveRequestSignature(Request $request): string {
        $principal = $request->principal;
        if ($principal is nonnull) return $this->formatIdentifier($principal);
        if ($request->route() is nonnull) {
            return $this->formatIdentifier('|'.$request->remoteAddress);
        }
        throw new \RuntimeException(
            'Unable to generate the request signature. Route unavailable.',
        );
    }

    protected function buildException(
        Request $request,
        int $maxAttempts,
        ?ResponseCallback $responseCallback,
        int $retryAfter,
        ?int $resetAt = null,
    ): \RuntimeException {
        $headers = $this->getHeaders($maxAttempts, 0, $retryAfter, $resetAt);
        return $responseCallback is nonnull
            ? new HttpResponseException($responseCallback($request, $headers))
            : new ThrottleRequestsException(
                'Too Many Attempts.',
                null,
                Dict\map($headers, $value ==> (string)$value),
            );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel returns the response. */
    protected function addHeaders(
        Response $response,
        int $maxAttempts,
        int $remainingAttempts,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?int $retryAfter = null,
    ): Response {
        $limitHeaders = keyset['x-ratelimit-limit', 'x-ratelimit-remaining'];
        foreach ($response->headers as $name => $value) {
            if (
                Str\lowercase($name) === 'x-ratelimit-remaining' &&
                (int)$value <= $remainingAttempts
            ) {
                return $response;
            }
        }
        foreach ($response->headers as $name => $_value) {
            if (C\contains($limitHeaders, Str\lowercase($name))) {
                unset($response->headers[$name]);
            }
        }
        foreach (
            $this->getHeaders($maxAttempts, $remainingAttempts, $retryAfter) as
                $key => $value
        ) {
            $response->headers[$key] = (string)$value;
        }
        return $response;
    }

    protected function getHeaders(
        int $maxAttempts,
        int $remainingAttempts,
        ?int $retryAfter = null,
        ?int $resetAt = null,
    ): dict<string, int> {
        $headers = dict[
            'X-RateLimit-Limit' => $maxAttempts,
            'X-RateLimit-Remaining' => $remainingAttempts,
        ];
        if ($retryAfter is nonnull) {
            $headers['Retry-After'] = $retryAfter;
            $headers['X-RateLimit-Reset'] =
                $resetAt ?? ($this->limiter->currentTime() + $retryAfter);
        }
        return $headers;
    }

    private function formatIdentifier(string $value): string {
        return
            self::$shouldHashKeys ? (\hash('sha1', $value) as string) : $value;
    }

    public static function shouldHashKeys(bool $shouldHashKeys = true): void {
        self::$shouldHashKeys = $shouldHashKeys;
    }
}
