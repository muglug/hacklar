namespace Lara\Test;

use namespace Lara;
use namespace HH\Lib\Str;

<<__EntryPoint>>
async function cookies_test(): Awaitable<void> {
  $key = \Illuminate\Encryption\Encrypter::generateKey(Lara\Cipher::AES256CBC);
  $old = new \Illuminate\Encryption\Encrypter($key, Lara\Cipher::AES256CBC);
  $crypt = (
    new \Illuminate\Encryption\Encrypter(
      \Illuminate\Encryption\Encrypter::generateKey(Lara\Cipher::AES256CBC),
      Lara\Cipher::AES256CBC,
    )
  )->previousKeys(vec[$key]);
  $middleware =
    new \Illuminate\Cookie\Middleware\EncryptCookies($crypt, keyset['clear']);
  $token = $old->sealCookie('theme', 'blue');
  $xsrf = $old->sealCookie('XSRF-TOKEN', 'csrf-fixture');
  $request = new \Illuminate\Http\Request(
    'GET',
    '/',
    '',
    dict['x-xsrf-token' => \rawurlencode($xsrf)],
    dict[
      'theme' => $token,
      'copied' => $token,
      'damaged' => 'invalid',
      'clear' => 'ok',
    ],
  );
  $response = await $middleware->handle($request, async $r ==> {
    invariant(
      $r->cookies === dict['theme' => 'blue', 'clear' => 'ok'],
      'Rotation, name binding, exclusions and tampering',
    );
    invariant(
      ($r->headers['x-xsrf-token'] ?? '') === 'csrf-fixture',
      'Encrypted XSRF-TOKEN echoed in a header',
    );
    $out = new \Illuminate\Http\Response(200, '');
    \Illuminate\Cookie\CookieJar::set(
      $out,
      'theme',
      'black; blue',
      shape('max_age' => 60),
    );
    \Illuminate\Cookie\CookieJar::set($out, 'clear', 'ok');
    \Illuminate\Cookie\CookieJar::forget(
      $out,
      'removed',
      shape('path' => '/specific'),
    );
    return $out;
  });
  $line = $response->headers['Set-Cookie'] ?? '';
  $value = Str\strip_prefix(Str\split($line, ';')[0], 'theme=');
  invariant(
    $crypt->openCookie('theme', \rawurldecode($value)) === 'black; blue' &&
      Str\contains($line, 'Max-Age=60'),
    'Cookie ciphertext and attributes',
  );
  invariant(
    Str\starts_with($response->additionalCookies[0], 'clear=ok;') &&
      Str\contains($response->additionalCookies[1], 'Max-Age=0'),
    'Multiple cookies and expiry',
  );
}
