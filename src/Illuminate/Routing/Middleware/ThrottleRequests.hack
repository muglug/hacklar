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

final class ThrottleRequests {
    private static bool $shouldHashKeys = true;

    public function __construct(private RateLimiter $limiter) {}

    public function using(arraykey $name): \Lara\Middleware {
        return (Request $request, \Lara\Handler $next) ==>
            $this->handle($request, $next, (string)$name);
    }

    public function with(
        int $maxAttempts = 60,
        num $decayMinutes = 1,
        string $prefix = '',
    ): \Lara\Middleware {
        return (Request $request, \Lara\Handler $next) ==> $this->handle(
            $request,
            $next,
            $maxAttempts,
            $decayMinutes,
            $prefix,
        );
    }

    public function handle(
        Request $request,
        \Lara\Handler $next,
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

    private async function handleRequestUsingNamedLimiter(
        Request $request,
        \Lara\Handler $next,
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

    private async function handleRequest(
        Request $request,
        \Lara\Handler $next,
        vec<Limit> $limits,
    ): Awaitable<Response> {
        foreach ($limits as $limit) {
            $key = (string)$limit->key;
            if (
                await $this->limiter->tooManyAttempts($key, $limit->maxAttempts)
            ) {
                $failure = await $this->buildException(
                    $request,
                    $key,
                    $limit->maxAttempts,
                    $limit->responseCallback,
                );
                throw $failure;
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
            $remaining = await $this->limiter
                ->retriesLeft($key, $limit->maxAttempts);
            $this->addHeaders($response, $limit->maxAttempts, $remaining);
        }
        return $response;
    }

    private function resolveMaxAttempts(arraykey $maxAttempts): int {
        if (!\is_numeric($maxAttempts)) {
            throw MissingRateLimiterException::forLimiter((string)$maxAttempts);
        }
        return (int)$maxAttempts;
    }

    private function resolveRequestSignature(Request $request): string {
        $principal = $request->principal;
        if ($principal is nonnull) return $this->formatIdentifier($principal);
        if ($request->route() is nonnull) {
            return $this->formatIdentifier('|'.$request->remoteAddress);
        }
        throw new \RuntimeException(
            'Unable to generate the request signature. Route unavailable.',
        );
    }

    private async function buildException(
        Request $request,
        string $key,
        int $maxAttempts,
        ?ResponseCallback $responseCallback,
    ): Awaitable<\RuntimeException> {
        $retryAfter = await $this->limiter->availableIn($key);
        $headers = $this->getHeaders($maxAttempts, 0, $retryAfter);
        return $responseCallback is nonnull
            ? new HttpResponseException($responseCallback($request, $headers))
            : new ThrottleRequestsException(
                'Too Many Attempts.',
                null,
                Dict\map($headers, $value ==> (string)$value),
            );
    }

    private function addHeaders(
        Response $response,
        int $maxAttempts,
        int $remainingAttempts,
    ): void {
        $limitHeaders = keyset['x-ratelimit-limit', 'x-ratelimit-remaining'];
        foreach ($response->headers as $name => $value) {
            if (
                Str\lowercase($name) === 'x-ratelimit-remaining' &&
                (int)$value <= $remainingAttempts
            ) {
                return;
            }
        }
        foreach ($response->headers as $name => $_value) {
            if (C\contains($limitHeaders, Str\lowercase($name))) {
                unset($response->headers[$name]);
            }
        }
        foreach (
            $this->getHeaders($maxAttempts, $remainingAttempts) as
                $key => $value
        ) {
            $response->headers[$key] = (string)$value;
        }
    }

    private function getHeaders(
        int $maxAttempts,
        int $remainingAttempts,
        ?int $retryAfter = null,
    ): dict<string, int> {
        $headers = dict[
            'X-RateLimit-Limit' => $maxAttempts,
            'X-RateLimit-Remaining' => $remainingAttempts,
        ];
        if ($retryAfter is nonnull) {
            $headers['Retry-After'] = $retryAfter;
            $headers['X-RateLimit-Reset'] =
                $this->limiter->currentTime() + $retryAfter;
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
