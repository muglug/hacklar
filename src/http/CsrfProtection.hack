namespace Lara;

use namespace HH\Lib\{C, Str};

final class CsrfProtection {
  const string COOKIE = 'XSRF-TOKEN';

  public function __construct(
    private vec<string> $except = vec[],
    private bool $allowSameSite = false,
  ) {}

  public async function handle(
    Request $request,
    Handler $next,
  ): Awaitable<Response> {
    foreach ($this->except as $path)
      if (\fnmatch($path, $request->path)) return await $next($request);

    $site = $request->headers['sec-fetch-site'] ?? '';
    $trusted = $request->scheme === 'https' &&
      (
        $site === 'same-origin' ||
        ($this->allowSameSite && $site === 'same-site')
      );
    if (!self::safe($request) && !$trusted) {
      $token = $request->csrfToken ?? FormToken::current($request);
      if ($token is null || !self::matches($request, $token))
        throw new HttpError(419, 'Page expired');
    }
    $response = await $next($request);
    self::cookie($response, $request->csrfToken ?? FormToken::issue($request));
    $response->headers['Cache-Control'] = 'private, no-store';
    return $response;
  }

  public static function safe(Request $request): bool {
    return C\contains(keyset['GET', 'HEAD', 'OPTIONS'], $request->method);
  }

  public static function matches(Request $request, string $known): bool {
    $form = $request->form['_token'] ?? null;
    $given = $request->headers['x-csrf-token'] ??
      \rawurldecode($request->headers['x-xsrf-token'] ?? '');
    if ($given === '' && $form is string) $given = $form;
    return \hash_equals($known, $given) === true;
  }

  public static function cookie(Response $response, string $token): void {
    $named = (string $line) ==> Str\starts_with($line, self::COOKIE.'=');
    if (
      $named($response->headers['Set-Cookie'] ?? '') ||
      C\any($response->additionalCookies, $named)
    ) return;
    Cookies::set($response, self::COOKIE, $token, shape('http_only' => false));
  }
}
