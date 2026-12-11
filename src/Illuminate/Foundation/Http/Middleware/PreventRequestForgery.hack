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
        // Unlike Laravel, an excluded path (a webhook) stays stateless: it
        // gets no XSRF-TOKEN cookie and may have no session.
        if ($this->inExceptArray($request)) return await $next($request);
        if (
            $this->isReading($request) ||
            $this->hasValidOrigin($request) ||
            $this->tokensMatch($request)
        ) {
            $response = await $next($request);
            if ($this->shouldAddXsrfTokenCookie())
                $this->addCookieToResponse($request, $response);
            $response->headers['Cache-Control'] = 'private, no-store';
            return $response;
        }
        throw new \Illuminate\Session\TokenMismatchException(
            'CSRF token mismatch.',
        );
    }

    // Determine if the HTTP request uses a 'read' verb.
    protected function isReading(\Illuminate\Http\Request $request): bool {
        return self::safe($request);
    }

    // Determine if the session and input CSRF tokens match. The session's
    // token is the request's form token.
    protected function tokensMatch(\Illuminate\Http\Request $request): bool {
        $known = $request->csrfToken ?? \Hacklar\FormToken::current($request);
        $token = $this->getTokenFromRequest($request);
        return $known is nonnull &&
            $token is nonnull &&
            \hash_equals($known, $token) === true;
    }

    // Get the CSRF token from the request: the _token input, then the
    // X-CSRF-TOKEN header, then the X-XSRF-TOKEN header. Laravel's
    // XSRF-TOKEN cookie is encrypted; here it holds the token URL-encoded.
    protected function getTokenFromRequest(
        \Illuminate\Http\Request $request,
    ): ?string {
        return self::givenToken($request);
    }

    // Add the CSRF token to the response cookies, unless the response
    // already sets one.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel returns the response. */
    protected function addCookieToResponse(
        \Illuminate\Http\Request $request,
        \Illuminate\Http\Response $response,
    ): \Illuminate\Http\Response {
        if (!self::hasCookie($response))
            $response->cookie($this->newCookie($request));
        return $response;
    }

    // Create a new "XSRF-TOKEN" cookie that contains the CSRF token.
    protected function newCookie(
        \Illuminate\Http\Request $request,
    ): \HackCompat\Http\Cookie {
        return self::tokenCookie(
            $request->csrfToken ?? \Hacklar\FormToken::issue($request),
        );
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
        $given = self::givenToken($request);
        return $given is nonnull && \hash_equals($known, $given) === true;
    }

    private static function givenToken(
        \Illuminate\Http\Request $request,
    ): ?string {
        $form = $request->input('_token');
        $given = $form is string && $form !== '' && $form !== '0'
            ? $form
            : ($request->headers['x-csrf-token'] ?? '');
        if ($given === '' || $given === '0')
            $given = \rawurldecode($request->headers['x-xsrf-token'] ?? '');
        return $given === '' || $given === '0' ? null : $given;
    }

    public static function cookie(
        \Illuminate\Http\Response $response,
        string $token,
    ): void {
        if (!self::hasCookie($response))
            $response->cookie(self::tokenCookie($token));
    }

    private static function hasCookie(
        \Illuminate\Http\Response $response,
    ): bool {
        $named = (string $line) ==> Str\starts_with($line, self::COOKIE.'=');
        return $named($response->headers['Set-Cookie'] ?? '') ||
            C\any($response->additionalCookies, $named);
    }

    private static function tokenCookie(
        string $token,
    ): \HackCompat\Http\Cookie {
        return new \HackCompat\Http\Cookie(
            self::COOKIE,
            $token,
            0,
            '/',
            null,
            null,
            false,
        );
    }
}
