namespace Illuminate\Cookie\Middleware;

use namespace HH\Lib\{C, Regex, Str};
final class EncryptCookies {
  public function __construct(
    private \Illuminate\Encryption\Encrypter $crypt,
    private keyset<string> $except = keyset[],
  ) {}
  public async function handle(
    \Illuminate\Http\Request $request,
    \Lara\Handler $next,
  ): Awaitable<\Illuminate\Http\Response> {
    foreach ($request->cookies as $name => $value) {
      if (C\contains($this->except, $name)) continue;
      try {
        $request->cookies[$name] =
          $this->crypt->openCookie($name, \rawurldecode($value));
      } catch (\Illuminate\Contracts\Encryption\DecryptException $_) {
        unset($request->cookies[$name]);
      }
    }
    $csrf = $request->headers['x-xsrf-token'] ?? null;
    if (
      $csrf is nonnull &&
      !C\contains(
        $this->except,
        \Illuminate\Foundation\Http\Middleware\PreventRequestForgery::COOKIE,
      )
    ) {
      try {
        $request->headers['x-xsrf-token'] = $this->crypt
          ->openCookie(
            \Illuminate\Foundation\Http\Middleware\PreventRequestForgery::COOKIE,
            \rawurldecode($csrf),
          );
      } catch (\Illuminate\Contracts\Encryption\DecryptException $_) {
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
