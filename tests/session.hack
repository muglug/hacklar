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
        $first->get('success') === 'Saved' &&
            $first->get('cart') === vec['one'],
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
    $empty = await \Illuminate\Session\Store::open(
        $store,
        60,
        session_request($fresh),
    );
    invariant($empty->get('cart') is null, 'Invalidation clears data');
}

async function session_data_contract(
    Lara\SessionStore $store,
): Awaitable<void> {
    $session = await \Illuminate\Session\Store::open(
        $store,
        60,
        new \Illuminate\Http\Request('GET', '/'),
    );
    $session->put(dict[
        'profile.name' => 'Ada',
        'profile.active' => false,
        'profile.empty' => null,
        'zero' => 0,
    ]);
    $session->put('explicit_null');
    invariant(
        $session->exists('profile.name', 'profile.empty') &&
            $session->exists(vec['explicit_null', 'zero']) &&
            $session->missing(vec['profile.empty', 'unknown']) &&
            !$session->missing('profile.empty') &&
            $session->has('profile.active', 'zero') &&
            !$session->has(vec['profile.active', 'profile.empty']) &&
            $session->hasAny('unknown', 'profile.active') &&
            !$session->hasAny(vec['unknown', 'profile.empty']),
        'Presence checks distinguish missing keys, null, and falsey values',
    );
    $profile = dict['name' => 'Ada', 'active' => false, 'empty' => null];
    invariant(
        ($session->all()['profile'] ?? null) === $profile &&
            $session->only(vec['zero', 'profile.name', 'profile']) ===
                dict['profile' => $profile, 'zero' => 0],
        'All returns the session data and only selects exact keys in their original order',
    );
    $remaining = $session->except(vec['profile.name', 'zero', 'unknown']);
    invariant(
        ($remaining['profile'] ?? null) ===
            dict['active' => false, 'empty' => null] &&
            !\HH\Lib\C\contains_key($remaining, 'zero') &&
            $session->get('profile.name') === 'Ada',
        'Except removes dotted paths from a copy',
    );
    $session->replace(dict['profile.name' => 'Grace', 'extra' => true]);
    invariant(
        $session->get('profile.name') === 'Grace' &&
            $session->get('profile.active') === false &&
            $session->get('extra') === true &&
            $session->get('zero') === 0,
        'Replace applies dotted updates and keeps other attributes',
    );

    $calls = new \HH\Lib\Ref(0);
    $compute = () ==> {
        $calls->value++;
        return 'calculated';
    };
    invariant(
        $session->remember('profile.active', $compute) === false &&
            $session->remember('explicit_null', $compute) === 'calculated' &&
            $session->remember('explicit_null', $compute) === 'calculated' &&
            $calls->value === 1 &&
            $session->remember('unset', () ==> null) is null &&
            $session->exists('unset') &&
            $session->remember('unset', $compute) === 'calculated' &&
            $calls->value === 2,
        'Remember evaluates only missing or null values and stores its result',
    );

    $session->put('items', vec[dict['label' => 'first']]);
    $session->put('items.0.label', 'edited');
    $session->put('items.1', 'extra');
    $session->push('items', 'last');
    $session->put('keyed', dict['label' => 'kept', 4 => 'sparse']);
    $session->push('keyed', 'appended');
    $session->push('fresh.items', 'first');
    $session->put('null_list');
    $session->push('null_list', 'first');
    invariant(
        $session->get('items') ===
            vec[dict['label' => 'edited'], 'extra', 'last'] &&
            $session->get('keyed') ===
                dict['label' => 'kept', 4 => 'sparse', 5 => 'appended'] &&
            $session->get('fresh.items') === vec['first'] &&
            $session->get('null_list') === vec['first'],
        'Dotted writes and appends retain vecs and preserve typed dict keys',
    );
    $session->put('numbered', dict['0' => 'string key']);
    $session->put('numbered.0', 'updated');
    invariant(
        $session->get('numbered') === dict['0' => 'updated'],
        'Dotted writes update existing numeric-string dict keys',
    );
    $session->put(dict[
        'counter.decimal' => '1.5',
        'counter.text' => '004',
        'counter.max' => \PHP_INT_MAX,
    ]);
    invariant(
        $session->increment('counter.missing') === 1 &&
            $session->decrement('counter.missing', 3) === -2 &&
            $session->decrement('counter.missing') === -3 &&
            $session->increment('counter.decimal', 2) === 3.5 &&
            $session->increment('counter.text') === 5 &&
            $session->increment('counter.max') is float,
        'Counters start at zero, accept numeric values, and promote integer overflow',
    );
    try {
        $session->increment('profile.name');
        invariant_violation('The session accepted a nonnumeric counter');
    } catch (\TypeError $_) {
        invariant(
            $session->get('profile.name') === 'Grace',
            'A failed counter preserves its value',
        );
    }
    invariant(
        $session->remove('profile.name') === 'Grace' &&
            $session->remove('profile.name') is null &&
            !$session->exists('profile.name') &&
            $session->exists('profile.active'),
        'Remove returns a dotted value and retains sibling attributes',
    );

    invariant(
        !$session->hasOldInput() && $session->getOldInput() === dict[],
        'Old input starts empty',
    );
    $session->flashInput(vec['temporary']);
    invariant(
        $session->getOldInput('0') === 'temporary',
        'Old input accepts vecs',
    );
    $input = dict[
        'fields' => dict['name' => 'Ada', 'blank' => null, 'active' => false],
    ];
    $session->flashInput($input);
    invariant(
        $session->hasOldInput() &&
            $session->hasOldInput('fields.active') &&
            !$session->hasOldInput('fields.blank') &&
            $session->getOldInput('fields.blank', $compute) is null &&
            $session->getOldInput('fields.unknown', $compute) ===
                'calculated' &&
            $calls->value === 3,
        'Old input keeps explicit null and evaluates missing-key defaults lazily',
    );
    $response = new \Illuminate\Http\Response(200, '');
    await $session->save($response);
    $request = session_request($response);
    $next = await \Illuminate\Session\Store::open($store, 60, $request);
    invariant(
        $next->getOldInput() === $input && $next->get('counter.missing') === -3,
        'Old input survives one save and session counter values persist',
    );
    await $next->save(new \Illuminate\Http\Response(200, ''));
    $last = await \Illuminate\Session\Store::open($store, 60, $request);
    invariant(
        !$last->hasOldInput() && $last->get('counter.missing') === -3,
        'Old input expires on the next save and leaves ordinary values in place',
    );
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
                'data' => dict[
                    'notice' =>
                        dict['sibling' => 'persisted', 'literal' => 'nested'],
                    'notice.literal' => 'exact',
                ],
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
    $withoutLiteral = $first->except(vec['notice.literal']);
    invariant(
        $first->get('notice.literal') === 'exact' &&
            $first->only(vec['notice.literal']) ===
                dict['notice.literal' => 'exact'] &&
            ($withoutLiteral['notice'] ?? null) ===
                dict[
                    'sibling' => 'persisted',
                    'literal' => 'nested',
                    'legacy' => 'from the previous format',
                ] &&
            !\HH\Lib\C\contains_key($withoutLiteral, 'notice.literal'),
        'Exact root keys take precedence over dotted paths for reads and exclusion',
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
    $session = Str\split(
        Str\split($response->additionalCookies[0], ';', 2)[0],
        '=',
        2,
    );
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
    $app = \Illuminate\Foundation\Application::configure()
        ->withMiddleware(($r, $next) ==> $guard->handle($r, $next))
        ->withRouting(
            ($routes, $_) ==> {
                $routes->get(
                    '/identity',
                    async $r ==> \Illuminate\Http\Response::json(
                        shape('user' => $r->principal),
                    ),
                );
            },
        )
        ->create();
    $missing =
        await $app->handle(new \Illuminate\Http\Request('GET', '/identity'));
    invariant(
        $missing->status === 401 &&
            !isset($missing->headers['WWW-Authenticate']),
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
        async ($user, $owner) ==> $user?->id === $owner
            ? null
            : new Lara\HttpError(403, 'Wrong owner'),
    );
    $typedApp = \Illuminate\Foundation\Application::configure()
        ->withMiddleware(($r, $next) ==> $typed->handle($r, $next))
        ->withRouting(($routes, $_) ==> {
            $routes->get('/owned/{owner}', async $r ==> {
                $user = $r->user<SessionTestUser>();
                await $ability->authorize(
                    $user,
                    $r->route()?->originalParameter('owner') ?? '',
                );
                invariant(
                    $user?->id === $r->principal && $r->user<string>() is null,
                    'The typed user and principal agree in the handler',
                );
                return new \Illuminate\Http\Response(204, '');
            });
        })
        ->create();
    $anonymous = await $typedApp->handle(
        new \Illuminate\Http\Request('GET', '/owned/service-account'),
    );
    invariant(
        $anonymous->status === 401 &&
            ($anonymous->headers['WWW-Authenticate'] ?? null) === 'Bearer',
        'Missing typed bearer credential includes its challenge',
    );
    $headers = dict['authorization' => 'Bearer demo-user-token'];
    $request = new \Illuminate\Http\Request(
        'GET',
        '/owned/service-account',
        '',
        $headers,
    );
    $response = await $typedApp->handle($request);
    invariant(
        $response->status === 204 &&
            $request->session is null &&
            $request->csrfToken is null &&
            !isset($response->headers['Set-Cookie']),
        'Typed stateless authentication passes the user to a policy',
    );
    $forbidden = await $typedApp->handle(
        new \Illuminate\Http\Request(
            'GET',
            '/owned/another-account',
            '',
            $headers,
        ),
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
    $read =
        new \Illuminate\Http\Request('GET', '/settings', '', dict[], $cookie);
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

async function in_memory_session_handlers(): Awaitable<void> {
    $clock = new Lara\Clock('UTC', 100);
    $array = new \Illuminate\Session\ArraySessionHandler($clock);
    $entry = shape('revision' => 'revision', 'contents' => "bytes\x00value");
    await $array->write('short', $entry, 5);
    await $array->write('long', $entry, 20);
    $clock->advance(5);
    invariant(
        await $array->read('short') === $entry && $array->validateId('short'),
        'Array sessions retain the complete entry through the expiration second',
    );
    $clock->advance(1);
    $expired = await $array->read('short');
    $retained = await $array->read('long');
    invariant(
        $expired is null &&
            $array->gc(20) === 1 &&
            !$array->validateId('short') &&
            $retained === $entry,
        'Array session collection removes only expired entries',
    );
    await $array->destroy('long');
    invariant(!$array->validateId('long'), 'Destroy removes an array session');
    await sessions_contract($array);
    await session_flash_contract($array);

    $null = new \Illuminate\Session\NullSessionHandler();
    await $null->write('ignored', $entry, 20);
    await $null->destroy('ignored');
    $ignored = await $null->read('ignored');
    invariant(
        $null->validateId('ignored') && $ignored is null && $null->gc(20) === 0,
        'The null handler accepts writes and retains no entries',
    );

    $middleware = new \Illuminate\Session\Middleware\StartSession($null, 60);
    $first = await $middleware->handle(
        new \Illuminate\Http\Request('GET', '/'),
        async $request ==> {
            ($request->session as nonnull)->put('volatile', 7);
            return new \Illuminate\Http\Response(200, '');
        },
    );
    $second = await $middleware->handle(
        session_request($first),
        async $request ==> new \Illuminate\Http\Response(
            200,
            (string)($request->session as nonnull)->get('volatile', 'missing'),
        ),
    );
    invariant(
        $second->body === 'missing',
        'The null session resets between requests',
    );
}

<<__EntryPoint>>
async function session_tests(): Awaitable<void> {
    await request_guard_contract();
    await in_memory_session_handlers();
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
        await session_data_contract($store);
        await session_flash_contract($store);
        await csrf_contract($store);
    } finally {
        await $db->close();
    }
}
