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

    public function __construct(
        protected vec<string> $except = vec[],
        protected bool $allowSameSite = false,
    ) {}

    public async function handle(
        \Illuminate\Http\Request $request,
        \HackCompat\Handler $next,
    ): Awaitable<\Illuminate\Http\Response> {
        if ($this->inExceptArray($request)) return await $next($request);

        $site = $request->headers['sec-fetch-site'] ?? '';
        $trusted = $site === 'same-origin' ||
            (
                ($this->allowSameSite || self::$sameSiteAllowed) &&
                $site === 'same-site'
            );
        if (!self::safe($request) && !$trusted) {
            $token =
                $request->csrfToken ?? \Hacklar\FormToken::current($request);
            if ($token is null || !self::matches($request, $token))
                throw new \Hacklar\HttpError(419, 'Page expired');
        }
        $response = await $next($request);
        self::cookie(
            $response,
            $request->csrfToken ?? \Hacklar\FormToken::issue($request),
        );
        $response->headers['Cache-Control'] = 'private, no-store';
        return $response;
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
