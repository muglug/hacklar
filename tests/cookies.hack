namespace Lara\Test;

use namespace Lara;
use namespace HH\Lib\Str;

<<__EntryPoint>>
async function cookies_test(): Awaitable<void> {
  $key = Lara\Encrypter::generate(Lara\Cipher::AES256CBC);
  $old = new Lara\Encrypter(Lara\Cipher::AES256CBC, $key);
  $crypt = new Lara\Encrypter(
    Lara\Cipher::AES256CBC,
    Lara\Encrypter::generate(Lara\Cipher::AES256CBC),
    vec[$key],
  );
  $middleware = new Lara\EncryptCookies($crypt, keyset['clear']);
  $token = $old->sealCookie('theme', 'blue');
  $xsrf = $old->sealCookie('XSRF-TOKEN', 'csrf-fixture');
  $request = new Lara\Request(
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
    $out = new Lara\Response(200, '');
    Lara\Cookies::set($out, 'theme', 'black; blue', shape('max_age' => 60));
    Lara\Cookies::set($out, 'clear', 'ok');
    Lara\Cookies::forget($out, 'removed', shape('path' => '/specific'));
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
