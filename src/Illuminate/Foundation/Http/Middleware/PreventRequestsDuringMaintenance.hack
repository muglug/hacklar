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

final class PreventRequestsDuringMaintenance {
    public function __construct(
        private Application $app,
        private vec<string> $except = vec[],
    ) {}

    public async function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        $path = self::requestPath($request);
        if (self::shouldPassThrough($request, $path, $this->getExcludedPaths()))
            return await $next($request);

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
            $cookie = $request->cookie(MaintenanceModeBypassCookie::NAME);
            if (
                $cookie is nonnull &&
                MaintenanceModeBypassCookie::isValid($cookie, $secret)
            ) return await $next($request);
        }

        $json = $request->expectsJson();
        $redirect = $payload['redirect'] ?? null;
        if (!$json && $redirect is nonnull) {
            $location = self::localRedirect($redirect);
            $target = Str\split($location, '?', 2)[0];
            if ($path !== self::normalizePath($target))
                return new Response(
                    302,
                    '',
                    dict[
                        'Location' => $location,
                        'Cache-Control' => 'no-store',
                    ],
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
                $status,
                $template,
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

    public function getExcludedPaths(): vec<string> {
        return $this->except;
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

    private function bypassResponse(
        Request $request,
        string $secret,
    ): Response {
        $intended = $request->session?->pull('url.intended');
        $location = $intended is string ? self::localRedirect($intended) : '/';
        $response = new Response(
            302,
            '',
            dict['Location' => $location, 'Cache-Control' => 'no-store'],
        );
        return $response->withCookie(
            MaintenanceModeBypassCookie::create(
                $secret,
                shape('secure' => $request->scheme === 'https'),
            ),
        );
    }

    private function getHeaders(
        MaintenanceModePayload $payload,
    ): dict<string, string> {
        $headers = dict['Cache-Control' => 'no-store'];
        $retry = $payload['retry'] ?? null;
        if ($retry is nonnull) $headers['Retry-After'] = (string)$retry;
        $refresh = $payload['refresh'] ?? null;
        if ($refresh is nonnull) $headers['Refresh'] = (string)$refresh;
        return $headers;
    }
}
