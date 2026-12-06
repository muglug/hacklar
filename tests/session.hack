namespace Lara\Test;

use namespace Lara;
use namespace HH\Lib\Str;

function session_request(
  \Illuminate\Http\Response $response,
): \Illuminate\Http\Request {
  $header = $response->headers['Set-Cookie'] ?? '';
  $pair = Str\split(Str\split($header, ';', 2)[0], '=', 2);
  return new \Illuminate\Http\Request(
    'GET',
    '/',
    '',
    dict[],
    dict[$pair[0] => $pair[1]],
  );
}
async function sessions_contract(Lara\SessionStore $store): Awaitable<void> {
  $guest = await \Illuminate\Session\Store::open(
    $store,
    60,
    new \Illuminate\Http\Request('GET', '/'),
  );
  $guest->put('cart', vec['one']);
  $guest->put('profile.name', 'Ada');
  $guest->put('profile.flags', dict['active' => false, 'empty' => null]);
  invariant(
    $guest->get('profile.name') === 'Ada' &&
      $guest->get('cart.0') === 'one' &&
      $guest->get('profile.flags.active', true) === false &&
      $guest->get('profile.flags.empty', 'fallback') is null &&
      $guest->get('profile.missing', () ==> 'fallback') === 'fallback',
    'Session reads use nested paths, preserve null and evaluate missing defaults',
  );
  invariant(
    $guest->pull('profile.name') === 'Ada',
    'Pull returns and removes a nested value',
  );
  $guest->forget(vec['profile.flags', 'absent']);
  invariant(
    $guest->get('profile.name', 'missing') === 'missing' &&
      $guest->get('profile.flags') is null,
    'Nested and list removal',
  );
  $guest->flash('success', 'Saved');
  $response = new \Illuminate\Http\Response(200, '');
  await $guest->save($response);
  $r = session_request($response);
  $first = await \Illuminate\Session\Store::open($store, 60, $r);
  invariant(
    $first->get('success') === 'Saved' && $first->get('cart') === vec['one'],
    'Session and flash',
  );
  $other = await \Illuminate\Session\Store::open($store, 60, $r);
  invariant(
    $other->get('success') === 'Saved',
    'Opening a session does not age flash data',
  );
  $first->put('left', 1);
  $other->put('right', 2);
  concurrent {
    await $first->save(new \Illuminate\Http\Response(200, ''));
    await $other->save(new \Illuminate\Http\Response(200, ''));
  }
  $merged = await \Illuminate\Session\Store::open($store, 60, $r);
  invariant(
    $merged->get('left') is null && $merged->get('right') === 2,
    'The last session writer wins',
  );
  $merged->forget('left');
  $merged->regenerate();
  $rotated = new \Illuminate\Http\Response(200, '');
  await $merged->save($rotated);
  $next = await \Illuminate\Session\Store::open(
    $store,
    60,
    session_request($rotated),
  );
  invariant(
    $next->get('right') === 2 && $next->get('left') is null,
    'Rotation preserves values',
  );
  $other->put('outdated', 'request');
  await $other->save(new \Illuminate\Http\Response(200, ''));
  $retained = await \Illuminate\Session\Store::open($store, 60, $r);
  invariant(
    $retained->get('cart') === vec['one'] &&
      $retained->get('outdated') === 'request',
    'Regenerate retains the old session unless destruction is requested',
  );
  $retained->regenerate(true);
  await $retained->save(new \Illuminate\Http\Response(200, ''));
  $revoked = await \Illuminate\Session\Store::open($store, 60, $r);
  invariant(
    $revoked->get('cart') is null,
    'Explicit destruction revokes the old session',
  );
  $next->invalidate();
  $fresh = new \Illuminate\Http\Response(200, '');
  await $next->save($fresh);
  $empty =
    await \Illuminate\Session\Store::open($store, 60, session_request($fresh));
  invariant($empty->get('cart') is null, 'Invalidation clears data');
}

async function session_flash_contract(
  Lara\SessionStore $store,
): Awaitable<void> {
  $token = Str\repeat('b', 64);
  $request = new \Illuminate\Http\Request(
    'GET',
    '/',
    '',
    dict[],
    dict[\Illuminate\Session\Store::COOKIE => $token],
  );
  await $store->write(
    \hash('sha256', $token) as string,
    shape(
      'revision' => Str\repeat('b', 32),
      'contents' => \serialize(shape(
        'data' => dict['notice' => dict['sibling' => 'persisted']],
        'flash' => dict['notice.legacy' => 'from the previous format'],
      )),
    ),
    60,
  );
  $first = await \Illuminate\Session\Store::open($store, 60, $request);
  invariant(
    $first->get('notice.legacy') === 'from the previous format' &&
      $first->get('notice.sibling') === 'persisted',
    'Earlier flash records load as nested values alongside regular data',
  );
  $first->put('items', vec[dict['label' => 'first', 'keep' => 1], 'second']);
  invariant(
    $first->pull('items.0.label') === 'first' &&
      $first->get('items.0.keep') === 1,
    'Nested removal traverses vectors and keeps siblings',
  );
  $first->forget('items.0');
  invariant(
    $first->get('items.0') is null && $first->get('items.1') === 'second',
    'Removing a vector index preserves the remaining index',
  );
  $first->keep();
  $first->keep(vec['notice.legacy']);
  $first->flash('notice.next');
  invariant($first->get('notice.next') === true, 'Flash defaults to true');
  $first->put('notice.next', 'edited');
  $first->now('notice.current', 'only this request');
  invariant(
    $first->get('notice.current') === 'only this request',
    'Now exposes its value immediately',
  );
  await $first->save(new \Illuminate\Http\Response(200, ''));
  $second = await \Illuminate\Session\Store::open($store, 60, $request);
  invariant(
    $second->get('notice.current') is null &&
      $second->get('notice.next') === 'edited' &&
      $second->get('notice.legacy') === 'from the previous format',
    'Save keeps the latest new and retained values and expires current-only flash',
  );
  $second->flash('notice.legacy', 'flashed again');
  await $second->save(new \Illuminate\Http\Response(200, ''));
  $third = await \Illuminate\Session\Store::open($store, 60, $request);
  invariant(
    $third->get('notice.next') is null &&
      $third->get('notice.legacy') === 'flashed again' &&
      $third->get('notice.sibling') === 'persisted',
    'Old dotted flash keys expire independently and flashing again renews a key',
  );
  $third->reflash();
  await $third->save(new \Illuminate\Http\Response(200, ''));
  $fourth = await \Illuminate\Session\Store::open($store, 60, $request);
  invariant(
    $fourth->get('notice.legacy') === 'flashed again',
    'Reflash retains all old flash values for another request',
  );
}

async function csrf_contract(Lara\SessionStore $store): Awaitable<void> {
  $sessions = new \Illuminate\Session\Middleware\StartSession($store, 60);
  $csrf = new \Illuminate\Foundation\Http\Middleware\PreventRequestForgery(
    vec['/signed/*'],
    true,
  );
  $response = await $sessions->handle(
    new \Illuminate\Http\Request('GET', '/form'),
    $r ==> $csrf->handle(
      $r,
      async $_ ==> new \Illuminate\Http\Response(200, 'form'),
    ),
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
  $ok = async (\Illuminate\Http\Request $_) ==>
    new \Illuminate\Http\Response(204, '');
  $withToken = new \Illuminate\Http\Request(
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
  $secure = new \Illuminate\Http\Request(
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
  invariant(
    (
      await $sessions->handle($secure, $r ==> $csrf->handle($r, $ok))
    )->status ===
      204,
    'Fetch Metadata uses the configured origin policy on HTTP too',
  );
  $excluded = new \Illuminate\Http\Request('POST', '/signed/webhook');
  $reply = await $csrf->handle($excluded, $ok);
  invariant(
    $reply->status === 204 && !isset($reply->headers['Set-Cookie']),
    'Excluded webhook can remain stateless',
  );
}

async function request_guard_contract(): Awaitable<void> {
  $guard = new \Illuminate\Auth\RequestGuard(
    async $r ==> ($r->headers['x-service-key'] ?? '') === 'demo-key'
      ? 'service-account'
      : null,
    null,
  );
  $app = \Illuminate\Foundation\Application::configure()->withMiddleware(
    ($r, $next) ==> $guard->handle($r, $next),
  );
  $app->withRouting(
    ($routes, $_) ==> $routes->get(
      '/identity',
      async $r ==>
        \Illuminate\Http\Response::json(shape('user' => $r->principal)),
    ),
  );
  $missing =
    await $app->handle(new \Illuminate\Http\Request('GET', '/identity'));
  invariant(
    $missing->status === 401 && !isset($missing->headers['WWW-Authenticate']),
    'An absent custom credential returns 401',
  );
  $good = await $app->handle(new \Illuminate\Http\Request(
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

  $typed = \Illuminate\Auth\TokenGuard::forUser(
    async $token ==> $token === 'demo-user-token'
      ? new SessionTestUser('service-account')
      : null,
    $user ==> $user->id,
  );
  $ability = new Lara\Ability<SessionTestUser, string>(
    async ($user, $owner) ==>
      $user?->id === $owner ? null : new Lara\HttpError(403, 'Wrong owner'),
  );
  $typedApp = \Illuminate\Foundation\Application::configure()
    ->withMiddleware(($r, $next) ==> $typed->handle($r, $next))
    ->withRouting(($routes, $_) ==> {
      $routes->get('/owned/{owner}', async $r ==> {
        $user = $r->user<SessionTestUser>();
        await $ability->authorize($user, $r->parameters['owner'] ?? '');
        invariant(
          $user?->id === $r->principal && $r->user<string>() is null,
          'The typed user and principal agree in the handler',
        );
        return new \Illuminate\Http\Response(204, '');
      });
    });
  $anonymous = await $typedApp->handle(
    new \Illuminate\Http\Request('GET', '/owned/service-account'),
  );
  invariant(
    $anonymous->status === 401 &&
      ($anonymous->headers['WWW-Authenticate'] ?? null) === 'Bearer',
    'Missing typed bearer credential includes its challenge',
  );
  $headers = dict['authorization' => 'Bearer demo-user-token'];
  $request =
    new \Illuminate\Http\Request('GET', '/owned/service-account', '', $headers);
  $response = await $typedApp->handle($request);
  invariant(
    $response->status === 204 &&
      $request->session is null &&
      $request->csrfToken is null &&
      !isset($response->headers['Set-Cookie']),
    'Typed stateless authentication passes the user to a policy',
  );
  $forbidden = await $typedApp->handle(
    new \Illuminate\Http\Request('GET', '/owned/another-account', '', $headers),
  );
  invariant($forbidden->status === 403, 'The policy can deny a typed user');
}

final class SessionTestUser {
  public function __construct(public string $id) {}
}

async function typed_session_contract(
  \Illuminate\Database\Connection $db,
): Awaitable<void> {
  $auth = new Lara\BrowserAuth($db);
  $token = Str\repeat('a', 64);
  $csrf = await Lara\BrowserAuth::issue($db, 'customer-42', $token, 60);
  $cookie = dict['__Host-lara' => $token];
  $lookups = new \HH\Lib\Ref(0);
  $active = new \HH\Lib\Ref(true);
  $guard = new \Illuminate\Auth\SessionGuard<SessionTestUser>(
    $auth,
    async $principal ==> {
      $lookups->value++;
      await \HH\Asio\usleep(1000);
      return $active->value ? new SessionTestUser($principal) : null;
    },
    '/sign-in',
  );
  $read = new \Illuminate\Http\Request('GET', '/settings', '', dict[], $cookie);
  $legacy = await $auth->authenticate(
    new \Illuminate\Http\Request('GET', '/settings', '', dict[], $cookie),
    async $request ==> \Illuminate\Http\Response::json(
      shape('principal' => $request->principal),
    ),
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
  $ok = async (\Illuminate\Http\Request $_) ==>
    new \Illuminate\Http\Response(200, '');
  $write =
    new \Illuminate\Http\Request('POST', '/settings', '', dict[], $cookie);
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
  $guest = new \Illuminate\Http\Request(
    'GET',
    '/settings',
    '',
    dict['accept' => 'text/html'],
    $cookie,
  );
  $guest->rawQuery = 'tab=security';
  $guest->session = await \Illuminate\Session\Store::open(
    new \Illuminate\Session\DatabaseSessionHandler($db),
    60,
    $guest,
  );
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
  $logout = new \Illuminate\Http\Request(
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
  $connection = $mysql
    ? \App\connect()
    : \Illuminate\Database\Connectors\SQLiteConnector::connect(':memory:');
  $db = await $connection;
  try {
    if ($mysql) {
      await $db->execute(Lara\Sql::raw(
        'CREATE TEMPORARY TABLE lara_session_data (id CHAR(64) PRIMARY KEY, revision CHAR(32) NOT NULL, contents TEXT NOT NULL, expires BIGINT NOT NULL)',
      ));
    } else {
      await \Illuminate\Database\Migrations\Migrator::run(
        $db,
        \App\migrations(),
      );
      await typed_session_contract($db);
    }
    $store = new \Illuminate\Session\DatabaseSessionHandler($db);
    await sessions_contract($store);
    await session_flash_contract($store);
    await csrf_contract($store);
  } finally {
    await $db->close();
  }
}
