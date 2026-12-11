namespace Illuminate\Foundation\Http\Middleware;

use namespace HH\Lib\{C, Str, Vec};
/* HAKANA_IGNORE[MissingFinalOrAbstract] VerifyCsrfToken and ValidateCsrfToken extend it, as in Laravel. */
class PreventRequestForgery {
    use \Illuminate\Support\InteractsWithTime;
    use Concerns\ExcludesPaths;
    const string COOKIE = 'XSRF-TOKEN';
    // Paths and same-site trust applied to every instance, as configured
    // through the application's middleware settings.
    private static vec<string> $neverVerify = vec[];
    private static bool $sameSiteAllowed = false;
    // Laravel's origin-only mode: only the Sec-Fetch-Site header is
    // trusted, and requests without a same-origin one are rejected.
    private static bool $originOnly = false;
    // Whether the XSRF-TOKEN cookie is added to the response.
    protected bool $addHttpCookie = true;

    public function __construct(
        protected vec<string> $except = vec[],
        protected bool $allowSameSite = false,
    ) {}

    public async function handle(
        \Illuminate\Http\Request $request,
        \HackCompat\Handler $next,
    ): Awaitable<\Illuminate\Http\Response> {
        if ($this->inExceptArray($request)) return await $next($request);

        if (!self::safe($request) && !$this->hasValidOrigin($request)) {
            $token =
                $request->csrfToken ?? \Hacklar\FormToken::current($request);
            if ($token is null || !self::matches($request, $token))
                throw new \Illuminate\Session\TokenMismatchException(
                    'CSRF token mismatch.',
                );
        }
        $response = await $next($request);
        if ($this->shouldAddXsrfTokenCookie())
            self::cookie(
                $response,
                $request->csrfToken ?? \Hacklar\FormToken::issue($request),
            );
        $response->headers['Cache-Control'] = 'private, no-store';
        return $response;
    }

    // Whether the Sec-Fetch-Site header vouches for the request; in
    // origin-only mode a request it does not vouch for is rejected.
    protected function hasValidOrigin(\Illuminate\Http\Request $request): bool {
        $site = $request->headers['sec-fetch-site'] ?? '';
        if ($site === 'same-origin') return true;
        if (
            $site === 'same-site' &&
            ($this->allowSameSite || self::$sameSiteAllowed)
        )
            return true;
        if (self::$originOnly)
            throw new \Illuminate\Http\Exceptions\OriginMismatchException(
                'Origin mismatch.',
            );
        return false;
    }

    // Determine if the XSRF-TOKEN cookie should be added to the response.
    public function shouldAddXsrfTokenCookie(): bool {
        return !self::$originOnly && $this->addHttpCookie;
    }

    // Determine if the cookie contents should be serialized.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function serialized(): bool {
        return \Illuminate\Cookie\Middleware\EncryptCookies::serialized(
            self::COOKIE,
        );
    }

    public static function useOriginOnly(bool $originOnly = true): void {
        self::$originOnly = $originOnly;
    }

    public static function except(vec<string> $uris): void {
        self::$neverVerify = Vec\unique(Vec\concat(self::$neverVerify, $uris));
    }

    public static function allowSameSite(bool $allow = true): void {
        self::$sameSiteAllowed = $allow;
    }

    public static function flushState(): void {
        self::$neverVerify = vec[];
        self::$sameSiteAllowed = false;
        self::$originOnly = false;
    }

    public function getExcludedPaths(): vec<string> {
        return Vec\concat($this->except, self::$neverVerify);
    }

    public static function safe(\Illuminate\Http\Request $request): bool {
        return C\contains(keyset['GET', 'HEAD', 'OPTIONS'], $request->method);
    }

    public static function matches(
        \Illuminate\Http\Request $request,
        string $known,
    ): bool {
        $form = $request->input('_token');
        $given = $form is string && $form !== '' && $form !== '0'
            ? $form
            : ($request->headers['x-csrf-token'] ?? '');
        if ($given === '' || $given === '0')
            $given = \rawurldecode($request->headers['x-xsrf-token'] ?? '');
        return \hash_equals($known, $given) === true;
    }

    public static function cookie(
        \Illuminate\Http\Response $response,
        string $token,
    ): void {
        $named = (string $line) ==> Str\starts_with($line, self::COOKIE.'=');
        if (
            $named($response->headers['Set-Cookie'] ?? '') ||
            C\any($response->additionalCookies, $named)
        ) return;
        $response->cookie(
            new \HackCompat\Http\Cookie(
                self::COOKIE,
                $token,
                0,
                '/',
                null,
                null,
                false,
            ),
        );
    }
}
