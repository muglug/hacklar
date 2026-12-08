namespace Illuminate\Foundation\Http\Middleware;

use namespace HH\Lib\{Regex, Str, Vec};
use type Facebook\XHP\HTML\{h1, main};
use type Illuminate\Contracts\Foundation\MaintenanceModePayload;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Http\MaintenanceModeBypassCookie;
use type Illuminate\Http\{Request, Response};
use type Hacklar\{View};
use type HackCompat\{Handler};
use type Laravel\Head\Head;

/* HAKANA_IGNORE[MissingFinalOrAbstract] CheckForMaintenanceMode extends it, as in Laravel. */
class PreventRequestsDuringMaintenance {
    private static vec<string> $neverPrevent = vec[];

    public function __construct(
        private Application $app,
        private vec<string> $except = vec[],
    ) {}

    public async function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        $path = self::requestPath($request);
        if ($this->inExceptArray($request)) return await $next($request);

        $payload = await $this->app->maintenanceMode()->data();
        if (
            $payload is null ||
            self::shouldPassThrough(
                $request,
                $path,
                $payload['except'] ?? vec[],
            )
        ) return await $next($request);

        $secret = $payload['secret'] ?? null;
        if ($secret is nonnull && $secret !== '') {
            if (\hash_equals($secret, $path))
                return $this->bypassResponse($request, $secret);
            if ($this->hasValidBypassCookie($request, $payload))
                return await $next($request);
        }

        $json = $request->expectsJson();
        $redirect = $payload['redirect'] ?? null;
        if (!$json && $redirect is nonnull) {
            $location = self::localRedirect($redirect);
            $target = Str\split($location, '?', 2)[0];
            if ($path !== self::normalizePath($target))
                return new \Illuminate\Http\RedirectResponse(
                    $location,
                    302,
                    dict['Cache-Control' => 'no-store'],
                );
        }

        $status = $payload['status'] ?? 503;
        invariant(
            $status >= 100 && $status <= 599,
            'Invalid maintenance status',
        );
        $headers = $this->getHeaders($payload);
        $template = $payload['template'] ?? null;
        if ($json) {
            $response = Response::json(
                shape('message' => 'Service Unavailable'),
                $status,
            );
        } else if ($template is nonnull) {
            $response = new Response(
                $template,
                $status,
                dict['Content-Type' => 'text/html; charset=UTF-8'],
            );
        } else {
            $response = await View::page(
                new Head('Service Unavailable'),
                <main><h1>Service Unavailable</h1></main>,
            );
            $response->status = $status;
        }
        foreach ($headers as $name => $value)
            $response->headers[$name] = $value;
        return $response;
    }

    protected function hasValidBypassCookie(
        Request $request,
        MaintenanceModePayload $data,
    ): bool {
        $secret = $data['secret'] ?? null;
        $cookie = $request->cookie(MaintenanceModeBypassCookie::NAME);
        return $secret is nonnull &&
            $secret !== '' &&
            $cookie is nonnull &&
            MaintenanceModeBypassCookie::isValid($cookie, $secret);
    }

    protected function inExceptArray(Request $request): bool {
        return self::shouldPassThrough(
            $request,
            self::requestPath($request),
            $this->getExcludedPaths(),
        );
    }

    public function getExcludedPaths(): vec<string> {
        return Vec\unique(Vec\concat($this->except, self::$neverPrevent));
    }

    // Paths that bypass maintenance mode for every instance of the middleware.
    public static function except(vec<string> $uris): void {
        self::$neverPrevent =
            Vec\unique(Vec\concat(self::$neverPrevent, $uris));
    }

    public static function flushState(): void {
        self::$neverPrevent = vec[];
    }

    private static function shouldPassThrough(
        Request $request,
        string $path,
        vec<string> $excluded,
    ): bool {
        foreach ($excluded as $except) {
            $pattern = '~\\A'.
                Str\join(
                    Vec\map(
                        Str\split(self::normalizePath($except), '*'),
                        $part ==> \preg_quote($part, '~') as string,
                    ),
                    '.*',
                ).
                '\\z~s';
            if (
                \preg_match($pattern, $path) === 1 ||
                \preg_match($pattern, $request->fullUrl()) === 1
            ) return true;
        }
        return false;
    }

    private static function requestPath(Request $request): string {
        return self::normalizePath(\rawurldecode($request->path));
    }

    private static function normalizePath(string $path): string {
        $trimmed = Str\trim($path, '/');
        return $trimmed === '' ? '/' : $trimmed;
    }

    private static function localRedirect(string $path): string {
        invariant(
            !Regex\matches($path, re'/[\x00-\x20\x5c\x7f]/') &&
                !Str\contains($path, '://'),
            'Expected a local maintenance redirect',
        );
        return '/'.Str\trim_left($path, '/');
    }

    protected function bypassResponse(
        Request $request,
        string $secret,
    ): \Illuminate\Http\RedirectResponse {
        $intended = $request->session?->pull('url.intended');
        $location = $intended is string ? self::localRedirect($intended) : '/';
        $response = new \Illuminate\Http\RedirectResponse(
            $location,
            302,
            dict['Cache-Control' => 'no-store'],
        );
        return $response->withCookie(
            MaintenanceModeBypassCookie::create(
                $secret,
                $request->scheme === 'https',
            ),
        );
    }

    protected function getHeaders(
        MaintenanceModePayload $data,
    ): dict<string, string> {
        $headers = dict['Cache-Control' => 'no-store'];
        $retry = $data['retry'] ?? null;
        if ($retry is nonnull) $headers['Retry-After'] = (string)$retry;
        $refresh = $data['refresh'] ?? null;
        if ($refresh is nonnull) $headers['Refresh'] = (string)$refresh;
        return $headers;
    }
}
