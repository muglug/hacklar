namespace Lara\Test;

use namespace Lara;
use namespace HH\Lib\Str;

function session_request(Lara\Response $response): Lara\Request {
  $header = $response->headers['Set-Cookie'] ?? '';
  $pair = Str\split(Str\split($header, ';', 2)[0], '=', 2);
  return new Lara\Request('GET', '/', '', dict[], dict[$pair[0] => $pair[1]]);
}
async function sessions_contract(Lara\SessionStore $store): Awaitable<void> {
  $guest = await Lara\Session::open($store, 60, new Lara\Request('GET', '/'));
  $guest->put('cart', vec['one']);
  $guest->flash('success', 'Saved');
  $response = new Lara\Response(200, '');
  await $guest->save($response);
  $r = session_request($response);
  $first = await Lara\Session::open($store, 60, $r);
  invariant(
    $first->get('success') === 'Saved' && $first->get('cart') === vec['one'],
    'Session and flash',
  );
  $other = await Lara\Session::open($store, 60, $r);
  invariant($other->get('success') is null, 'Flash consumed only once');
  $first->put('left', 1);
  $other->put('right', 2);
  concurrent {
    await $first->save(new Lara\Response(200, ''));
    await $other->save(new Lara\Response(200, ''));
  }
  $merged = await Lara\Session::open($store, 60, $r);
  invariant(
    $merged->get('left') === 1 && $merged->get('right') === 2,
    'Concurrent writes merge',
  );
  $merged->forget('left');
  $merged->regenerate();
  $rotated = new Lara\Response(200, '');
  await $merged->save($rotated);
  $next = await Lara\Session::open($store, 60, session_request($rotated));
  invariant(
    $next->get('right') === 2 && $next->get('left') is null,
    'Rotation preserves values',
  );
  $other->put('outdated', 'request');
  try {
    await $other->save(new Lara\Response(200, ''));
    throw new \LogicException('Stale writer revived rotated session');
  } catch (Lara\HttpError $error) {
    invariant($error->status === 409, 'Old session rejected');
  }
  $revoked = await Lara\Session::open($store, 60, $r);
  invariant($revoked->get('cart') is null, 'Old cookie revoked');
  $next->invalidate();
  $fresh = new Lara\Response(200, '');
  await $next->save($fresh);
  $empty = await Lara\Session::open($store, 60, session_request($fresh));
  invariant($empty->get('cart') is null, 'Invalidation clears data');
}
async function csrf_contract(Lara\SessionStore $store): Awaitable<void> {
  $sessions = new Lara\Sessions($store, 60);
  $csrf = new Lara\CsrfProtection(vec['/signed/*'], true);
  $response = await $sessions->handle(
    new Lara\Request('GET', '/form'),
    $r ==> $csrf->handle($r, async $_ ==> new Lara\Response(200, 'form')),
  );
  $csrfCookie = $response->headers['Set-Cookie'] ?? '';
  $parts = Str\split(Str\split($csrfCookie, ';', 2)[0], '=', 2);
  invariant(
    $parts[0] === 'XSRF-TOKEN' && !Str\contains($csrfCookie, 'HttpOnly'),
    'JavaScript can copy its CSRF cookie',
  );
  $session =
    Str\split(Str\split($response->additionalCookies[0], ';', 2)[0], '=', 2);
  $cookies = dict[$session[0] => $session[1]];
  $ok = async (Lara\Request $_) ==> new Lara\Response(204, '');
  $withToken = new Lara\Request(
    'POST',
    '/form',
    '',
    dict['x-xsrf-token' => $parts[1]],
    $cookies,
  );
  invariant(
    (
      await $sessions->handle($withToken, $r ==> $csrf->handle($r, $ok))
    )->status ===
      204,
    'Session-bound XSRF header allows the write',
  );
  $secure = new Lara\Request(
    'POST',
    '/form',
    '',
    dict['sec-fetch-site' => 'same-site'],
    $cookies,
  );
  $secure->scheme = 'https';
  invariant(
    (
      await $sessions->handle($secure, $r ==> $csrf->handle($r, $ok))
    )->status ===
      204,
    'HTTPS same-site request accepted by an opted-in application',
  );
  $secure->scheme = 'http';
  try {
    await $sessions->handle($secure, $r ==> $csrf->handle($r, $ok));
    invariant_violation('Plain HTTP Fetch Metadata bypassed CSRF');
  } catch (Lara\HttpError $error) {
    invariant(
      $error->status === 419,
      'CSRF token required without secure Fetch Metadata',
    );
  }
  $excluded = new Lara\Request('POST', '/signed/webhook');
  $reply = await $csrf->handle($excluded, $ok);
  invariant(
    $reply->status === 204 && !isset($reply->headers['Set-Cookie']),
    'Excluded webhook can remain stateless',
  );
}

async function request_guard_contract(): Awaitable<void> {
  $guard = new Lara\RequestGuard(
    async $r ==> ($r->headers['x-service-key'] ?? '') === 'demo-key'
      ? 'service-account'
      : null,
    null,
  );
  $app = Lara\Application::configure()->withMiddleware(
    ($r, $next) ==> $guard->handle($r, $next),
  );
  $app->withRouting(
    ($routes, $_) ==> $routes->get(
      '/identity',
      async $r ==> Lara\Response::json(shape('user' => $r->principal)),
    ),
  );
  $missing = await $app->handle(new Lara\Request('GET', '/identity'));
  invariant(
    $missing->status === 401 && !isset($missing->headers['WWW-Authenticate']),
    'An absent custom credential returns 401',
  );
  $good = await $app->handle(new Lara\Request(
    'GET',
    '/identity',
    '',
    dict['x-service-key' => 'demo-key'],
  ));
  invariant(
    $good->status === 200 &&
      $good->body === '{"user":"service-account"}' &&
      !isset($good->headers['Set-Cookie']),
    'Custom stateless guard supplies the principal',
  );

  $typed = Lara\TokenGuard::forUser(
    async $token ==> $token === 'demo-user-token'
      ? new SessionTestUser('service-account')
      : null,
    $user ==> $user->id,
  );
  $ability = new Lara\Ability<SessionTestUser, string>(
    async ($user, $owner) ==>
      $user?->id === $owner ? null : new Lara\HttpError(403, 'Wrong owner'),
  );
  $typedApp = Lara\Application::configure()
    ->withMiddleware(($r, $next) ==> $typed->handle($r, $next))
    ->withRouting(($routes, $_) ==> {
      $routes->get('/owned/{owner}', async $r ==> {
        $user = $r->user<SessionTestUser>();
        await $ability->authorize($user, $r->parameters['owner'] ?? '');
        invariant(
          $user?->id === $r->principal && $r->user<string>() is null,
          'The typed user and principal agree in the handler',
        );
        return new Lara\Response(204, '');
      });
    });
  $anonymous =
    await $typedApp->handle(new Lara\Request('GET', '/owned/service-account'));
  invariant(
    $anonymous->status === 401 &&
      ($anonymous->headers['WWW-Authenticate'] ?? null) === 'Bearer',
    'Missing typed bearer credential includes its challenge',
  );
  $headers = dict['authorization' => 'Bearer demo-user-token'];
  $request = new Lara\Request('GET', '/owned/service-account', '', $headers);
  $response = await $typedApp->handle($request);
  invariant(
    $response->status === 204 &&
      $request->session is null &&
      $request->csrfToken is null &&
      !isset($response->headers['Set-Cookie']),
    'Typed stateless authentication passes the user to a policy',
  );
  $forbidden = await $typedApp->handle(
    new Lara\Request('GET', '/owned/another-account', '', $headers),
  );
  invariant($forbidden->status === 403, 'The policy can deny a typed user');
}

final class SessionTestUser {
  public function __construct(public string $id) {}
}

async function typed_session_contract(Lara\Database $db): Awaitable<void> {
  $auth = new Lara\BrowserAuth($db);
  $token = Str\repeat('a', 64);
  $csrf = await Lara\BrowserAuth::issue($db, 'customer-42', $token, 60);
  $cookie = dict['__Host-lara' => $token];
  $lookups = new \HH\Lib\Ref(0);
  $active = new \HH\Lib\Ref(true);
  $guard = new Lara\SessionGuard<SessionTestUser>(
    $auth,
    async $principal ==> {
      $lookups->value++;
      await \HH\Asio\usleep(1000);
      return $active->value ? new SessionTestUser($principal) : null;
    },
    '/sign-in',
  );
  $read = new Lara\Request('GET', '/settings', '', dict[], $cookie);
  $legacy = await $auth->authenticate(
    new Lara\Request('GET', '/settings', '', dict[], $cookie),
    async $request ==>
      Lara\Response::json(shape('principal' => $request->principal)),
  );
  $legacyJson = Lara\Testing\Client::jsonObject($legacy);
  invariant(
    $legacy->status === 200 &&
      ($legacyJson['principal'] ?? null) === 'customer-42',
    'Legacy authentication still exposes the session identity',
  );
  concurrent {
    $first = await $guard->user($read);
    $second = await $guard->user($read);
  }
  invariant(
    $first is nonnull &&
      $first->id === 'customer-42' &&
      $first->id === $second?->id &&
      $first->id === $read->user<SessionTestUser>()?->id &&
      $read->principal === $first->id &&
      $read->csrfToken === $csrf &&
      $lookups->value === 1,
    'Typed auth resolves a session user once across concurrent readers',
  );
  $ok = async (Lara\Request $_) ==> new Lara\Response(200, '');
  $write = new Lara\Request('POST', '/settings', '', dict[], $cookie);
  try {
    await $guard->authenticate($write, $ok);
    invariant_violation('A browser write bypassed CSRF');
  } catch (Lara\HttpError $error) {
    invariant(
      $error->status === 403 && $lookups->value === 1,
      'CSRF fails before loading the provider',
    );
  }

  $active->value = false;
  $guest = new Lara\Request(
    'GET',
    '/settings',
    '',
    dict['accept' => 'text/html'],
    $cookie,
  );
  $guest->rawQuery = 'tab=security';
  $guest->session =
    await Lara\Session::open(new Lara\SqlSessionStore($db), 60, $guest);
  $response = await $guard->authenticate($guest, $ok);
  $guestPage = await $guard->guest($guest, $ok, '/settings');
  invariant(
    $response->status === 303 &&
      ($response->headers['Location'] ?? null) === '/sign-in' &&
      $auth->intended($guest, '/') === '/settings?tab=security' &&
      $guestPage->status === 200 &&
      $guest->user<SessionTestUser>() is null &&
      $guest->principal is null &&
      $lookups->value === 2,
    'A missing user is a memoized guest on the next request',
  );
  $active->value = true;
  $logout = new Lara\Request(
    'POST',
    '/logout',
    '',
    dict['x-csrf-token' => $csrf],
    $cookie,
  );
  $beforeLogout = await $guard->user($logout);
  await $auth->logout($logout);
  $afterLogout = await $guard->user($logout);
  invariant(
    $beforeLogout is nonnull &&
      $afterLogout is null &&
      $logout->user<SessionTestUser>() is null &&
      $logout->principal is null,
    'Logout clears a typed user within the same request',
  );
}

<<__EntryPoint>>
async function session_tests(): Awaitable<void> {
  await request_guard_contract();
  $mysql = \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
  $connection =
    $mysql ? \App\connect() : Lara\SqliteDriver::connect(':memory:');
  $db = await $connection;
  try {
    if ($mysql) {
      await $db->execute(Lara\Sql::raw(
        'CREATE TEMPORARY TABLE lara_session_data (id CHAR(64) PRIMARY KEY, revision CHAR(32) NOT NULL, contents TEXT NOT NULL, expires BIGINT NOT NULL)',
      ));
    } else {
      await Lara\Migrator::run($db, \App\migrations());
      await typed_session_contract($db);
    }
    $store = new Lara\SqlSessionStore($db);
    await sessions_contract($store);
    await csrf_contract($store);
  } finally {
    await $db->close();
  }
}
