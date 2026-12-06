namespace Lara;

use namespace HH\Lib\{C, Regex, Str};

enum SameSite: string as string {
  STRICT = 'Strict';
  LAX = 'Lax';
  NONE = 'None';
}
type CookieOptions = shape(
  ?'path' => string,
  ?'domain' => string,
  ?'secure' => bool,
  ?'http_only' => bool,
  ?'same_site' => SameSite,
  ?'max_age' => int,
  ?'expires' => int,
);

abstract final class Cookies {
  public static function set(
    Response $response,
    string $name,
    string $value,
    CookieOptions $options = shape(),
  ): void {
    $secure = $options['secure'] ?? true;
    $site = $options['same_site'] ?? SameSite::LAX;
    $path = $options['path'] ?? '/';
    $domain = Str\lowercase($options['domain'] ?? '');
    invariant(
      Regex\matches($name, re'/^[A-Za-z0-9!#$%&\x27*+.^_\x60|~-]+$/D'),
      'Invalid cookie name',
    );
    invariant(
      Regex\matches($path, re'~^/[\x20-\x3a\x3c-\x7e]*$~D') &&
        ($domain === '' || Regex\matches($domain, re'/^\.?[a-z0-9.-]+$/D')),
      'Invalid cookie scope',
    );
    invariant(
      $secure ||
        (
          $site !== SameSite::NONE &&
          !Str\starts_with($name, '__Host-') &&
          !Str\starts_with($name, '__Secure-')
        ),
      'Cookie requires HTTPS',
    );
    invariant(
      !Str\starts_with($name, '__Host-') || ($domain === '' && $path === '/'),
      'Invalid host cookie scope',
    );
    $line = $name.'='.\rawurlencode($value).'; Path='.$path;
    if ($domain !== '') $line .= '; Domain='.$domain;
    if ($secure) $line .= '; Secure';
    if ($options['http_only'] ?? true) $line .= '; HttpOnly';
    $line .= '; SameSite='.$site;
    $age = $options['max_age'] ?? null;
    if ($age is nonnull)
      $line .= '; Max-Age='.(string)$age;
    $expires = $options['expires'] ?? null;
    if ($expires is nonnull)
      $line .= '; Expires='.\gmdate('D, d M Y H:i:s', $expires).' GMT';
    $response->cookie($line);
  }
  public static function forget(
    Response $response,
    string $name,
    CookieOptions $options = shape(),
  ): void {
    $options['max_age'] = 0;
    $options['expires'] = 1;
    self::set($response, $name, '', $options);
  }
}

final class EncryptCookies {
  public function __construct(
    private Encrypter $crypt,
    private keyset<string> $except = keyset[],
  ) {}
  public async function handle(
    Request $request,
    Handler $next,
  ): Awaitable<Response> {
    foreach ($request->cookies as $name => $value) {
      if (C\contains($this->except, $name)) continue;
      try {
        $request->cookies[$name] =
          $this->crypt->openCookie($name, \rawurldecode($value));
      } catch (\UnexpectedValueException $_) {
        unset($request->cookies[$name]);
      }
    }
    $csrf = $request->headers['x-xsrf-token'] ?? null;
    if (
      $csrf is nonnull && !C\contains($this->except, CsrfProtection::COOKIE)
    ) {
      try {
        $request->headers['x-xsrf-token'] = $this->crypt
          ->openCookie(CsrfProtection::COOKIE, \rawurldecode($csrf));
      } catch (\UnexpectedValueException $_) {
        unset($request->headers['x-xsrf-token']);
      }
    }
    $response = await $next($request);
    foreach ($response->headers as $key => $line)
      if (Str\lowercase($key) === 'set-cookie')
        $response->headers[$key] = $this->seal($line);
    foreach ($response->additionalCookies as $i => $line)
      $response->additionalCookies[$i] = $this->seal($line);
    return $response;
  }

  private function seal(string $line): string {
    $parts = Str\split($line, ';', 2);
    $pair = Str\split($parts[0], '=', 2);
    invariant(C\count($pair) === 2, 'Malformed Set-Cookie header');
    $name = $pair[0];
    if (C\contains($this->except, $name)) return $line;
    $attrs = isset($parts[1]) ? ';'.$parts[1] : '';
    return $name.
      '='.
      \rawurlencode($this->crypt->sealCookie($name, \rawurldecode($pair[1]))).
      $attrs;
  }
}
