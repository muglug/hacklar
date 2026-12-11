namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\{C, Str, Vec};
use type Hacklar\{Clock, Method, Sql};
use type HackCompat\Session\SessionHandlerInterface;
use type HackCompat\{Handler};
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Cache\LockTimeoutException;
use type Illuminate\Contracts\Encryption\Encrypter as EncrypterContract;
use type Illuminate\Cookie\Middleware\EncryptCookies;
use type Illuminate\Database\{Connection, DatabaseManager};
use type Illuminate\Encryption\Encrypter;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Http\Middleware\TrustProxies;
use type Illuminate\Routing\{Redirector, Router, UrlGenerator};
use type Illuminate\Session\Middleware\StartSession;
use type Illuminate\Session\{
    CookieSessionHandler,
    DatabaseSessionHandler,
    SessionManager,
    Store,
};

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

// Saves the session and adds its cookie to the response, as StartSession
// does after the request.
async function save_session(
    Store $session,
    Response $response,
): Awaitable<void> {
    await $session->save();
    $response->withCookies(vec[
        new \HackCompat\Http\Cookie($session->getName(), $session->getId()),
    ]);
}

function session_response_cookies(Response $response): dict<string, string> {
    $primary = ($response->headers['Set-Cookie'] ?? null) as nonnull;
    $cookies = dict[];
    foreach (Vec\concat(vec[$primary], $response->additionalCookies) as $line) {
        $pair = Str\split(Str\split($line, ';', 2)[0], '=', 2);
        $cookies[$pair[0]] = $pair[1];
    }
    return $cookies;
}
async function sessions_contract(
    SessionHandlerInterface $store,
): Awaitable<void> {
    $guest = await \Illuminate\Session\Store::open(
        $store,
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
    $response = new \Illuminate\Http\Response('', 200);
    await save_session($guest, $response);
    $r = session_request($response);
    $first = await \Illuminate\Session\Store::open($store, $r);
    invariant(
        $first->get('success') === 'Saved' &&
            $first->get('cart') === vec['one'],
        'Session and flash',
    );
    $other = await \Illuminate\Session\Store::open($store, $r);
    invariant(
        $other->get('success') === 'Saved',
        'Opening a session does not age flash data',
    );
    $first->put('left', 1);
    $other->put('right', 2);
    concurrent {
        await $first->save();
        await $other->save();
    }
    $merged = await \Illuminate\Session\Store::open($store, $r);
    invariant(
        $merged->get('left') is null && $merged->get('right') === 2,
        'The last session writer wins',
    );
    $merged->forget('left');
    await $merged->regenerate();
    $rotated = new \Illuminate\Http\Response('', 200);
    await save_session($merged, $rotated);
    $next = await \Illuminate\Session\Store::open(
        $store,
        session_request($rotated),
    );
    invariant(
        $next->get('right') === 2 && $next->get('left') is null,
        'Rotation preserves values',
    );
    $other->put('outdated', 'request');
    await $other->save();
    $retained = await \Illuminate\Session\Store::open($store, $r);
    invariant(
        $retained->get('cart') === vec['one'] &&
            $retained->get('outdated') === 'request',
        'Regenerate retains the old session unless destruction is requested',
    );
    await $retained->regenerate(true);
    await $retained->save();
    $revoked = await \Illuminate\Session\Store::open($store, $r);
    invariant(
        $revoked->get('cart') is null,
        'Explicit destruction revokes the old session',
    );
    await $next->invalidate();
    $fresh = new \Illuminate\Http\Response('', 200);
    await save_session($next, $fresh);
    $empty =
        await \Illuminate\Session\Store::open($store, session_request($fresh));
    invariant($empty->get('cart') is null, 'Invalidation clears data');
}

async function session_data_contract(
    SessionHandlerInterface $store,
): Awaitable<void> {
    $session = await \Illuminate\Session\Store::open(
        $store,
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
    $response = new \Illuminate\Http\Response('', 200);
    await save_session($session, $response);
    $request = session_request($response);
    $next = await \Illuminate\Session\Store::open($store, $request);
    invariant(
        $next->getOldInput() === $input && $next->get('counter.missing') === -3,
        'Old input survives one save and session counter values persist',
    );
    await $next->save();
    $last = await \Illuminate\Session\Store::open($store, $request);
    invariant(
        !$last->hasOldInput() && $last->get('counter.missing') === -3,
        'Old input expires on the next save and leaves ordinary values in place',
    );
}

async function session_flash_contract(
    SessionHandlerInterface $store,
): Awaitable<void> {
    $token = Str\repeat('b', 40);
    $request = new \Illuminate\Http\Request(
        'GET',
        '/',
        '',
        dict[],
        dict[\Illuminate\Session\Store::COOKIE => $token],
    );
    await $store->write(
        $token,
        \serialize(dict[
            'notice' => dict[
                'sibling' => 'persisted',
                'literal' => 'nested',
                'legacy' => 'from the previous format',
            ],
            'notice.literal' => 'exact',
            '_flash' => dict['new' => vec[], 'old' => vec['notice.legacy']],
        ]),
    );
    $first = await \Illuminate\Session\Store::open($store, $request);
    invariant(
        $first->get('notice.legacy') === 'from the previous format' &&
            $first->get('notice.sibling') === 'persisted',
        'Stored flash records load as nested values alongside regular data',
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
    await $first->save();
    $second = await \Illuminate\Session\Store::open($store, $request);
    invariant(
        $second->get('notice.current') is null &&
            $second->get('notice.next') === 'edited' &&
            $second->get('notice.legacy') === 'from the previous format',
        'Save keeps the latest new and retained values and expires current-only flash',
    );
    $second->flash('notice.legacy', 'flashed again');
    await $second->save();
    $third = await \Illuminate\Session\Store::open($store, $request);
    invariant(
        $third->get('notice.next') is null &&
            $third->get('notice.legacy') === 'flashed again' &&
            $third->get('notice.sibling') === 'persisted',
        'Old dotted flash keys expire independently and flashing again renews a key',
    );
    $third->reflash();
    await $third->save();
    $fourth = await \Illuminate\Session\Store::open($store, $request);
    invariant(
        $fourth->get('notice.legacy') === 'flashed again',
        'Reflash retains all old flash values for another request',
    );
}

async function request_flash_contract(
    SessionHandlerInterface $store,
): Awaitable<void> {
    $request = new \Illuminate\Http\Request('POST', '/');
    $request->query = dict['name' => 'query', 'page' => 2];
    $request->form = dict[
        'name' => null,
        'rows' =>
            vec[dict['name' => 'first'], dict['name' => null, 'other' => 2]],
        4 => 'integer key',
        '08' => 'string key',
    ];
    $session = await \Illuminate\Session\Store::open($store, $request);
    $request->session = $session;
    $session->put('cart', 'keep');
    $request->flash();
    invariant(
        $request->old() === $request->array() &&
            $request->old('name', 'fallback') is null &&
            $request->old('page') === 2,
        'Flashing input preserves body precedence, explicit nulls and query fields',
    );

    $request->flashExcept('page', '4');
    invariant(
        $request->old('page') is null &&
            $request->old('4') is null &&
            $request->old('08') === 'string key',
        'Variadic exclusion resolves numeric aliases and keeps other keys',
    );

    $request->flashOnly('name', 'rows.1.name', 4, '08', 'absent');
    $response = new \Illuminate\Http\Response('', 200);
    await save_session($session, $response);

    $next = session_request($response);
    $nextSession = await \Illuminate\Session\Store::open($store, $next);
    $next->session = $nextSession;
    invariant(
        $next->old() ===
            dict[
                'name' => null,
                'rows' => dict[1 => dict['name' => null]],
                4 => 'integer key',
                '08' => 'string key',
            ] &&
            $next->old('rows.1.name', 'fallback') is null &&
            $next->old('absent', 'fallback') === 'fallback',
        'Selecting old input persists only present fields and preserves indexes',
    );
    await $nextSession->save();

    $after = session_request($response);
    $afterSession = await \Illuminate\Session\Store::open($store, $after);
    $after->session = $afterSession;
    invariant($after->old() === dict[], 'Old input expires after one request');
    $after->query = dict['new' => 'value'];
    $after->flash();
    $afterSession->flash('notice', 'keep');
    $after->flush();
    invariant(
        $after->old() === dict[] &&
            $afterSession->get('notice') === 'keep' &&
            $afterSession->get('cart') === 'keep',
        'Flushing old input keeps other flashed and persistent data',
    );
    await $afterSession->save();

    $last = session_request($response);
    $lastSession = await \Illuminate\Session\Store::open($store, $last);
    $last->session = $lastSession;
    invariant(
        $last->old('new', 'fallback') === 'fallback' &&
            $lastSession->get('notice') === 'keep' &&
            $lastSession->get('cart') === 'keep',
        'The next request sees the flushed input and retains unrelated session data',
    );
}

function session_navigation_urls(): void {
    $root = new Request('GET', '/', '', dict['Host' => 'EXAMPLE.COM:80']);
    $root->rawQuery = 'z=2&a=first+item&a=%2f';
    $path = new Request(
        'GET',
        '/some%20path///',
        '',
        dict['Host' => '[2001:DB8::1]:8443'],
    );
    $path->scheme = 'https';
    $path->query = dict['mutated' => 'data only'];
    invariant(
        $root->url() === 'http://example.com' &&
            $root->fullUrl() === 'http://example.com/?z=2&a=first+item&a=%2f' &&
            $path->url() === 'https://[2001:db8::1]:8443/some%20path' &&
            $path->fullUrl() === $path->url(),
        'Request URLs normalize the authority and preserve wire path and query outside input mutation',
    );
    foreach (
        vec[
            'bad.test:65536',
            'a..b',
            'a.test@b.test',
            'a.test, b.test',
            '[1234]',
        ] as $host
    ) {
        $unsafe = new Request(
            'GET',
            "//\\\t//location.test/page",
            '',
            dict['Host' => $host],
        );
        $unsafe->rawQuery = 'x=1';
        invariant(
            $unsafe->url() === '/location.test/page' &&
                $unsafe->fullUrl() === '/location.test/page?x=1',
            'Malformed authority falls back to an origin-relative URL',
        );
    }
    invariant(
        (new Request('GET', '/'))->fullUrl() === '/',
        'A request without a host retains its relative root path',
    );
}

async function session_navigation_contract(
    SessionHandlerInterface $store,
): Awaitable<void> {
    $router = new Router();
    $sessions = new StartSession($store);
    $unattached = new Request('GET', '/page');
    $opened = $sessions->getSession($unattached);
    invariant(
        $unattached->session is null && $opened->getHandler() === $store,
        'getSession builds a session without attaching it to the request',
    );
    $stack = vec[
        (Request $request, Handler $next) ==>
            $sessions->handle($request, $next),
    ];
    $previous = async (Request $request) ==> {
        $session = $request->session as nonnull;
        if (!$session->hasPreviousUri()) $session->passwordConfirmed();
        if ($request->path === '/accepted') {
            $request->acceptPrecognition();
            $session->put('preview_only', true);
        }
        return Response::json(shape(
            'url' => $session->previousUrl(),
            'route' => $session->previousRoute(),
            'precognitive' => $request->isPrecognitive(),
        ));
    };
    $router->named(
        vec[Method::GET, Method::POST],
        'navigation.page',
        '/page',
        $previous,
        $stack,
    );
    $router->named(
        Method::GET,
        'navigation.accepted',
        '/accepted',
        $previous,
        $stack,
    );
    $router->get('/unnamed', $previous)->middleware($stack);

    $proxies = new TrustProxies(vec['10.0.0.0/8']);
    $request = new Request('GET', '/page', '', dict[
        'Host' => 'internal.example',
        'x-forwarded-host' => 'PUBLIC.EXAMPLE:8443',
        'x-forwarded-proto' => 'https',
    ]);
    $request->remoteAddress = '10.0.0.12';
    $request->rawQuery = 'z=2&a=first+item&a=%2f';
    $before = \time();
    $first = await $proxies->handle(
        $request,
        $current ==> $router->dispatch($current),
    );
    $cookie = session_request($first)->cookies;
    $saved = await Store::open($store, session_request($first));
    $stamp = $saved->get('auth.password_confirmed_at');
    $public = 'https://public.example:8443/page?z=2&a=first+item&a=%2f';
    invariant(
        $first->body === '{"url":null,"route":null,"precognitive":false}' &&
            $saved->hasPreviousUri() &&
            $saved->previousUrl() === $public &&
            $saved->previousRoute() === 'navigation.page' &&
            $stamp is int &&
            $stamp >= $before &&
            $stamp <= \time(),
        'Navigation is visible only after the handler returns and passwords confirm with a Unix timestamp',
    );

    $attempt = new Request(
        'GET',
        '/page',
        '',
        dict['Precognition' => 'true'],
        $cookie,
    );
    $attempt->rawQuery = 'step=attempt';
    $attempted = await $router->dispatch($attempt);
    $saved = await Store::open($store, session_request($attempted));
    invariant(
        $attempt->isAttemptingPrecognition() &&
            !$attempt->isPrecognitive() &&
            $saved->previousUrl() === '/page?step=attempt' &&
            $saved->previousRoute() === 'navigation.page',
        'A precognition header alone does not suppress navigation',
    );
    foreach (
        vec[
            tuple('GET', '/page', dict['X-Requested-With' => 'XMLHttpRequest']),
            tuple('GET', '/page', dict['X-Moz' => 'PreFetch']),
            tuple('GET', '/page', dict['Purpose' => 'PREFETCH']),
            tuple('GET', '/page', dict['Sec-Purpose' => ' PREFETCH;prerender']),
            tuple('GET', '/accepted', dict['Precognition' => 'true']),
            tuple('HEAD', '/page', dict[]),
            tuple('POST', '/page', dict[]),
        ] as list($method, $pathName, $headers)
    ) {
        $ignored = new Request($method, $pathName, '', $headers, $cookie);
        $ignored->rawQuery = 'step=ignored';
        $reply = await $router->dispatch($ignored);
        $saved = await Store::open($store, session_request($reply));
        invariant(
            $ignored->isPrecognitive() === ($pathName === '/accepted') &&
                $saved->previousUrl() === '/page?step=attempt' &&
                $saved->previousRoute() === 'navigation.page' &&
                !$saved->exists('preview_only'),
            'The %s %s request preserves saved navigation and precognition leaves saved attributes untouched',
            $method,
            $pathName,
        );
    }
    $unmatched = await $sessions->handle(
        new Request('GET', '/unmatched', '', dict[], $cookie),
        $previous,
    );
    $saved = await Store::open($store, session_request($unmatched));
    invariant(
        $saved->previousUrl() === '/page?step=attempt',
        'A route-less request preserves the saved URL',
    );

    $unnamed = await $router->dispatch(
        new Request('GET', '/unnamed', '', dict[], $cookie),
    );
    $saved = await Store::open($store, session_request($unnamed));
    invariant(
        $saved->previousUrl() === '/unnamed' &&
            $saved->previousRoute() is null &&
            $saved->exists('_previous.route') &&
            $saved->get('auth.password_confirmed_at') === $stamp,
        'An unnamed route stores its URL and clears the previous name',
    );
}

async function navigation_redirect_contract(
    SessionHandlerInterface $store,
): Awaitable<void> {
    $request = new Request('GET', '/welcome', '', dict[
        'Host' => 'EXAMPLE.test',
        'Referer' =>
            'HTTPS://example.test:443/referral?tag=a+plus&tag=%2f#section',
    ]);
    $request->scheme = 'https';
    $session = await Store::open($store, $request);
    $request->session = $session;
    $session->setPreviousUrl('https://example.test/history?raw=%2f');
    $redirector = new Redirector($request);
    $back = $redirector->back(
        307,
        dict['location' => '//wrong.test', 'X-Context' => 'kept'],
        '/fallback',
    );
    invariant(
        $back->status === 307 &&
            $back->headers ===
                dict[
                    'X-Context' => 'kept',
                    'location' => '/referral?tag=a+plus&tag=%2f#section',
                    'Content-Type' => 'text/html; charset=utf-8',
                ],
        'A same-origin referrer wins over saved navigation and produces one local Location header',
    );
    foreach (
        vec[
            'https://wrong.test/redirect',
            'http://example.test/redirect',
            'https://example.test:444/redirect',
            'https://user@example.test/redirect',
            '//wrong.test/redirect',
            '/%2fwrong.test/redirect',
            '/%5cwrong.test/redirect',
            "/path\r\nLocation: https://wrong.test/",
        ] as $referer
    ) {
        $request->headers['referer'] = $referer;
        invariant(
            UrlGenerator::previous($request) === '/history?raw=%2f',
            'An unsafe referrer falls through to the saved local navigation',
        );
    }
    $session->setPreviousUrl('https://wrong.test/history');
    invariant(
        UrlGenerator::previous($request, '/fallback') === '/fallback' &&
            UrlGenerator::previous($request, '//wrong.test') === '/',
        'Unsafe history and fallbacks resolve to a local default',
    );

    $router = new Router();
    $router->named(
        vec[Method::GET, Method::POST],
        'protected',
        '/private',
        async $r ==> (new Redirector($r))->guest(
            '/login',
            303,
            dict['Cache-Control' => 'no-store'],
        ),
    );
    $request->path = '/private';
    $request->rawQuery = 'tab=security&sort=%2f';
    $guest = await $router->dispatch($request);
    invariant(
        $guest->status === 303 &&
            ($guest->headers['Location'] ?? null) === '/login' &&
            ($guest->headers['Cache-Control'] ?? null) === 'no-store' &&
            $session->get('url.intended') === '/private?tab=security&sort=%2f',
        'A matched ordinary GET stores the current destination for the guest redirect',
    );
    await save_session($session, $guest);

    $signedIn = session_request($guest);
    $signedIn->scheme = 'https';
    $signedIn->headers['Host'] = 'example.test';
    $reopened = await Store::open($store, $signedIn);
    $signedIn->session = $reopened;
    $after = new Redirector($signedIn);
    invariant(
        $after->getIntendedUrl() === '/private?tab=security&sort=%2f' &&
            (
                $after->intended('/home', 303, dict['X-Context' => 'kept'])
                    ->headers['Location'] ??
                null
            ) ===
                '/private?tab=security&sort=%2f' &&
            ($after->intended('/home')->headers['Location'] ?? null) ===
                '/home',
        'The intended target survives a new request and is consumed once',
    );
    $reopened->put('auth.intended', '/legacy');
    invariant(
        ($after->intended()->headers['Location'] ?? null) === '/legacy' &&
            $reopened->missing('auth.intended'),
        'Sessions written before the canonical intended key can still complete their redirects',
    );
    $reopened->put('auth.intended', '/legacy');
    $reopened->put('url.intended', '//wrong.test/invalid');
    invariant(
        $after->getIntendedUrl() is null &&
            ($after->intended('/home')->headers['Location'] ?? null) ===
                '/home' &&
            $reopened->missing(vec['url.intended', 'auth.intended']),
        'An unsafe stored value is consumed and cannot revive a stale legacy intent',
    );
    invariant(
        $after->setIntendedUrl('https://EXAMPLE.test:443/local')
            ->getIntendedUrl() ===
            '/local' &&
            ($after->intended()->headers['Location'] ?? null) === '/local',
        'Explicit intent normalizes a validated same-origin absolute URL',
    );
    try {
        $after->setIntendedUrl('https://wrong.test/cross-origin');
        invariant_violation('Expected a cross-origin intent to throw');
    } catch (\HH\InvariantException $error) {
        invariant(
            $error->getMessage() === 'Intended URL must be local' &&
                $after->getIntendedUrl() is null,
            'Explicit intent rejects a cross-origin write',
        );
    }

    $request->method = 'POST';
    $request->headers['referer'] = 'https://example.test/previous';
    await $router->dispatch($request);
    invariant(
        ($redirector->intended()->headers['Location'] ?? null) === '/previous',
        'A non-GET guest redirect uses previous navigation',
    );
    $request->method = 'GET';
    $request->headers['accept'] = 'application/json';
    $request->headers['referer'] = 'https://example.test/previous-json';
    await $router->dispatch($request);
    invariant(
        ($redirector->intended()->headers['Location'] ?? null) ===
            '/previous-json',
        'A JSON guest redirect uses previous navigation',
    );
}

async function csrf_contract(SessionHandlerInterface $store): Awaitable<void> {
    $sessions = new \Illuminate\Session\Middleware\StartSession($store);
    $csrf = new \Illuminate\Foundation\Http\Middleware\PreventRequestForgery(
        vec['/signed/*'],
        true,
    );
    $response = await $sessions->handle(
        new \Illuminate\Http\Request('GET', '/form'),
        $r ==> $csrf->handle(
            $r,
            async $_ ==> new \Illuminate\Http\Response('form', 200),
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
        new \Illuminate\Http\Response('', 204);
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
    $plain = new \Illuminate\Foundation\Http\Middleware\PreventRequestForgery();
    $sameSite = new \Illuminate\Http\Request(
        'POST',
        '/form',
        '',
        dict['sec-fetch-site' => 'same-site'],
    );
    $configuration = new \Illuminate\Foundation\Configuration\Middleware();
    $chained = $configuration->validateCsrfTokens(vec['/hooks/*'])
        ->preventRequestForgery(vec[], false, true)
        ->trustProxies(null, null);
    $hooked = await $plain->handle(
        new \Illuminate\Http\Request('POST', '/hooks/a'),
        $ok,
    );
    $trustedSameSite =
        await $sessions->handle($sameSite, $r ==> $plain->handle($r, $ok));
    $excludedPaths = $plain->getExcludedPaths();
    \Illuminate\Foundation\Http\Middleware\PreventRequestForgery::flushState();
    $rejected = null;
    try {
        await $sessions->handle(
            new \Illuminate\Http\Request('POST', '/hooks/a'),
            $r ==> $plain->handle($r, $ok),
        );
    } catch (\Illuminate\Session\TokenMismatchException $_) {
        $rejected = 419;
    }
    invariant(
        $chained === $configuration &&
            $hooked->status === 204 &&
            $trustedSameSite->status === 204 &&
            $excludedPaths === vec['/hooks/*'] &&
            $rejected === 419,
        'Configured forgery exclusions and same-site trust apply to every instance',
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
    $ability = new Hacklar\Ability<SessionTestUser, string>(
        async ($user, $owner) ==> $user?->id === $owner
            ? null
            : new Hacklar\HttpError(403, 'Wrong owner'),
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
                return new \Illuminate\Http\Response('', 204);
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

final class SessionTestUser
    implements \Illuminate\Contracts\Auth\Authenticatable {
    public function __construct(public string $id) {}

    public function getAuthIdentifierName(): string {
        return 'id';
    }

    public function getAuthIdentifier(): string {
        return $this->id;
    }

    public function getAuthPasswordName(): string {
        return 'password';
    }

    public function getAuthPassword(): ?string {
        return null;
    }
}

async function typed_session_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $auth = new Hacklar\BrowserAuth($db);
    $token = Str\repeat('a', 64);
    $csrf = await Hacklar\BrowserAuth::issue($db, 'customer-42', $token, 60);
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
    $legacyJson = (
        (new \Illuminate\Testing\TestResponse($legacy))->json() as dict<_, _>
    );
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
        new \Illuminate\Http\Response('', 200);
    $write =
        new \Illuminate\Http\Request('POST', '/settings', '', dict[], $cookie);
    try {
        await $guard->authenticate($write, $ok);
        invariant_violation('A browser write bypassed CSRF');
    } catch (Hacklar\HttpError $error) {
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
        $guest,
    );
    $response = await $guard->authenticate($guest, $ok);
    $guestPage =
        await $guard->redirectIfAuthenticated($guest, $ok, '/settings');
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

final class SessionTestUserProvider
    implements \Illuminate\Contracts\Auth\UserProvider<SessionTestUser> {
    public int $rehashes = 0;

    public async function retrieveById(
        string $identifier,
    ): Awaitable<?SessionTestUser> {
        return $identifier === 'guard-customer' || $identifier === 'guard-next'
            ? new SessionTestUser($identifier)
            : null;
    }

    public function retrieveByCredentials(
        dict<string, string> $credentials,
    ): Awaitable<?SessionTestUser> {
        return $this->retrieveById($credentials['id'] ?? '');
    }

    public async function validateCredentials(
        SessionTestUser $user,
        dict<string, string> $credentials,
    ): Awaitable<bool> {
        return ($credentials['id'] ?? $user->id) === $user->id &&
            ($credentials['password'] ?? '') === 'test-password';
    }

    public async function rehashPasswordIfRequired(
        SessionTestUser $_user,
        dict<string, string> $_credentials,
        bool $_force = false,
    ): Awaitable<void> {
        $this->rehashes++;
    }
}

async function stateful_guard_contract(Connection $db): Awaitable<void> {
    $provider = new SessionTestUserProvider();
    $guard = \Illuminate\Auth\SessionGuard::withProvider<SessionTestUser>(
        new Hacklar\BrowserAuth($db),
        $provider,
        $user ==> $user->id,
        '/sign-in',
    );
    $id = 'guard-customer';
    $valid = dict['id' => $id, 'password' => 'test-password'];
    $invalid = dict['id' => $id, 'password' => 'wrong'];
    $request = new Request('POST', '/sign-in');
    $validated = await $guard->validate($valid);
    $rejected = await $guard->validate($invalid);
    $failed = await $guard->attempt($request, $invalid, true);
    $denied =
        await $guard->attemptWhen($request, $valid, async $_ ==> false, true);
    $guest = await $guard->guest($request);
    invariant(
        $validated &&
            !$rejected &&
            $failed is null &&
            $denied is null &&
            $guest &&
            $provider->rehashes === 0 &&
            $request->cookies === dict[],
        'Validation and rejected credential attempts leave request and session state alone',
    );
    $replacement = new SessionTestUserProvider();
    $guard->setProvider($replacement);
    $swapped = $guard->getProvider() === $replacement;
    $guard->setProvider($provider);
    invariant(
        $swapped && $guard->getProvider() === $provider,
        'The credential provider can be replaced',
    );

    $once = new Request('GET', '/');
    $before = await $guard->user($once);
    $hadUser = $guard->hasUser($once);
    $authenticated = await $guard->once($once, $valid);
    $onceId = await $guard->id($once);
    $freshGuest = await $guard->guest(new Request('GET', '/'));
    invariant(
        $before is null &&
            !$hadUser &&
            $guard->hasUser($once) &&
            $authenticated &&
            $onceId === $id &&
            $once->user<SessionTestUser>()?->id === $id &&
            $once->csrfToken is null &&
            $once->cookies === dict[] &&
            $freshGuest,
        'Once overrides a guest lookup only for the current request',
    );
    await $guard->logout($once);
    $loggedOut = await $guard->guest($once);
    $missing = await $guard->onceUsingId($once, 'missing');
    $known = await $guard->onceUsingId($once, $id);
    invariant(
        $loggedOut && $missing is null && $known?->id === $id,
        'Request-only logout clears the identity and onceUsingId returns a nullable user',
    );
    $basicHeader = (string $password) ==> dict[
        'Authorization' => 'Basic '.\base64_encode($id.':'.$password),
    ];
    $basicOnce = new Request('GET', '/', '', $basicHeader('test-password'));
    await $guard->onceBasic($basicOnce, 'id', dict[]);
    $basicId = await $guard->id($basicOnce);
    $basicRejected = null;
    try {
        await $guard->onceBasic(
            new Request('GET', '/', '', $basicHeader('wrong')),
            'id',
        );
    } catch (\Hacklar\HttpError $error) {
        $basicRejected = $error;
    }
    $basicLogin = new Request('POST', '/', '', $basicHeader('test-password'));
    $basicResponse = await $guard->basic($basicLogin, 'id', dict[]);
    $missingCredentials = null;
    try {
        await $guard->basic(new Request('GET', '/'));
    } catch (\Hacklar\HttpError $error) {
        $missingCredentials = $error;
    }
    invariant(
        $basicOnce->getUser() === $id &&
            $basicOnce->getPassword() === 'test-password' &&
            $basicId === $id &&
            $basicRejected?->status === 401 &&
            ($basicRejected?->headers['WWW-Authenticate'] ?? null) ===
                'Basic' &&
            $basicResponse is nonnull &&
            $missingCredentials?->status === 401 &&
            (new Request('GET', '/'))->getUser() is null,
        'HTTP Basic credentials authenticate once or log in',
    );

    $response = await $guard->attempt($request, $valid, true);
    $signedIn = await $guard->check($request);
    invariant(
        $response is nonnull &&
            $signedIn &&
            !$request->sessionWasRecalled() &&
            $provider->rehashes === 4,
        'A credential login persists a session and rehashes only on successful use',
    );
    $cookies = session_response_cookies($response);
    $csrf = $request->csrfToken;
    $secret = $cookies[Hacklar\RememberLogin::COOKIE] ?? null;
    invariant(
        $csrf is nonnull &&
            $secret is nonnull &&
            ($cookies['__Host-lara'] ?? '') !== '',
        'Login returns cookies and installs the rotated CSRF token on the request',
    );
    $read = new Request('GET', '/settings', '', dict[], $cookies);
    $regularId = await $guard->id($read);
    $remembered = await $guard->viaRemember($read);
    invariant(
        $regularId === $id && !$remembered,
        'The existing browser session resolves the provider on a subsequent request',
    );

    if ($db->dialect() === Hacklar\Dialect::SQLITE) {
        await $db->execute(Hacklar\Sql::raw(
            "CREATE TEMP TRIGGER test_guard_failed_login BEFORE INSERT ON lara_sessions ".
            "WHEN NEW.principal = 'guard-rejected' BEGIN SELECT RAISE(ABORT, 'test login rejected'); END",
        ));
        try {
            await $guard->login($read, new SessionTestUser('guard-rejected'));
            invariant_violation('The fixture must abort the session insert');
        } catch (\Exception $error) {
            invariant(
                Str\contains($error->getMessage(), 'test login rejected'),
                'Session insertion failed inside the database transaction',
            );
        }
        $afterFailedLogin = await $guard->id($read);
        $nextRead = await $guard->id(
            new Request('GET', '/settings', '', dict[], $cookies),
        );
        invariant(
            $afterFailedLogin === $id &&
                $read->cookies === $cookies &&
                $nextRead === $id,
            'A failed login does not publish cookies or revoke the original session',
        );
    }
    await $db->execute(
        Hacklar\Sql::raw(
            'UPDATE lara_sessions SET expires = 1 WHERE principal = ',
        )
            ->then(Hacklar\Sql::value($id)),
    );
    $remember = new Hacklar\RememberLogin($db);
    $recall = new Request('GET', '/settings', '', dict[], $cookies);
    invariant(
        await $guard->guest($recall),
        'An expired browser session is a guest',
    );
    $recalled = await $remember->handle($recall, async $restored ==> {
        $remembered = await $guard->viaRemember($restored);
        $restoredId = await $guard->id($restored);
        invariant(
            $remembered && $restoredId === $id,
            'Remember middleware replaces the stale guest lookup and identifies recall',
        );
        return new Response('', 204);
    });
    $renewed = session_response_cookies($recalled);
    $renewed[Hacklar\RememberLogin::COOKIE] = $secret;
    $restoredCsrf = $recall->csrfToken as nonnull;
    invariant(
        ($renewed['__Host-lara'] ?? null) !== ($cookies['__Host-lara'] ?? null),
        'Remember restores a new session token',
    );

    $badLogout = new Request('POST', '/logout', '', dict[], $renewed);
    try {
        await $guard->logout($badLogout);
        invariant_violation('A browser logout requires CSRF');
    } catch (Hacklar\HttpError $error) {
        invariant(
            $error->status === 403,
            'Invalid CSRF keeps the live session',
        );
    }
    $logout = new Request(
        'POST',
        '/logout',
        '',
        dict['x-csrf-token' => $restoredCsrf],
        $renewed,
    );
    invariant(
        await $guard->check($logout),
        'The pending logout has a typed user',
    );
    $expired = session_response_cookies(await $guard->logout($logout));
    $afterLogout = await $guard->guest($logout);
    $oldSession = await $guard->guest(
        new Request('GET', '/settings', '', dict[], $renewed),
    );
    invariant(
        $afterLogout &&
            $logout->user<SessionTestUser>() is null &&
            ($expired['__Host-lara'] ?? null) === '' &&
            ($expired[Hacklar\RememberLogin::COOKIE] ?? null) === '' &&
            $oldSession,
        'Logout clears typed state and deletes the browser session and remember credential',
    );
    $replay = new Request('GET', '/settings', '', dict[], $renewed);
    await $remember->handle($replay, async $restored ==> {
        invariant(
            !await $guard->viaRemember($restored),
            'Logout prevents future recall',
        );
        return new Response('', 204);
    });

    $byId = new Request('GET', '/');
    invariant(
        await $guard->loginUsingId($byId, 'missing') is null,
        'Unknown identifiers do not create a session',
    );
    $result = await $guard->loginUsingId($byId, $id, true);
    $signedInId = await $guard->id($byId);
    invariant(
        $result is nonnull &&
            $result[0]->id === $id &&
            (session_response_cookies($result[1])['__Host-lara'] ?? '') !==
                '' &&
            $signedInId === $id,
        'Login by identifier returns the user and cookie-bearing response',
    );
    concurrent {
        $first = await $guard->login($byId, new SessionTestUser($id));
        $second = await $guard->login($byId, new SessionTestUser($id), true);
    }
    $firstRequest = session_request($first);
    $secondRequest = session_request($second);
    $firstIsLive = await $guard->check($firstRequest);
    $secondIsLive = await $guard->check($secondRequest);
    $currentId = await $guard->id($byId);
    invariant(
        $firstIsLive !== $secondIsLive && $currentId === $id,
        'Concurrent logins leave just the last rotated session live',
    );
    await $guard->logout($byId);
}

async function stateful_guard_transaction_contract(
    Connection $db,
): Awaitable<void> {
    $guard = \Illuminate\Auth\SessionGuard::withProvider<SessionTestUser>(
        new Hacklar\BrowserAuth($db),
        new SessionTestUserProvider(),
        $user ==> $user->id,
    );
    $request = new Request('GET', '/');
    $store = await Store::open(
        new \Illuminate\Session\ArraySessionHandler(120),
        $request,
    );
    $request->session = $store;
    $store->put('fixture', 'keep');
    $previous = await $guard->login(
        $request,
        new SessionTestUser('guard-customer'),
        true,
    );
    $cookieSession = $store->getId();
    $cookies = $request->cookies;
    $version = $request->sessionAuthVersion();
    $csrf = $request->csrfToken;
    $cold = session_request($previous);
    try {
        await $db->transaction(async $_ ==> {
            $response =
                await $guard->login($cold, new SessionTestUser('guard-next'));
            $observed = await $guard->id($cold);
            invariant(
                session_request($response)->cookies !== $cold->cookies &&
                    $observed === 'guard-customer' &&
                    $cold->sessionAuthVersion() === 0,
                'A savepoint can prepare its response while the request sees the previous session',
            );
            throw new \RuntimeException('rollback login');
        });
    } catch (\RuntimeException $error) {
        invariant(
            $error->getMessage() === 'rollback login',
            'The outer transaction was aborted',
        );
    }
    invariant(
        await $guard->id($cold) === 'guard-customer',
        'Outer rollback preserves the typed original identity and browser token',
    );

    $responses = await $db->transaction(async $tx ==> {
        // Direct transaction executors are used by the account login path.
        $first = await (new Hacklar\BrowserAuth($tx))->login(
            $request,
            'guard-customer',
        );
        try {
            await $tx->savepoint(async $_ ==> {
                await $guard->logout($request);
                throw new \RuntimeException('rollback savepoint logout');
            });
        } catch (\RuntimeException $error) {
            invariant(
                $error->getMessage() === 'rollback savepoint logout',
                'The inner savepoint was aborted',
            );
        }
        $last = await $guard->login(
            $request,
            new SessionTestUser('guard-next'),
            true,
        );
        invariant(
            $request->cookies === $cookies &&
                $request->sessionAuthVersion() === $version &&
                $request->csrfToken === $csrf &&
                $store->getId() === $cookieSession &&
                $store->get('fixture') === 'keep' &&
                $request->user<SessionTestUser>()?->id === 'guard-customer',
            'Neither a direct executor nor a nested guard changes the request before commit',
        );
        $tx->afterCommit(async () ==> {
            invariant(
                $request->user<SessionTestUser>()?->id === 'guard-next',
                'Commit callbacks see the new typed identity',
            );
        });
        return tuple($first, $last);
    });
    list($first, $last) = $responses;
    $oldWasRevoked = await $guard->guest(session_request($previous));
    $supersededWasRevoked = await $guard->guest(session_request($first));
    $latestId = await $guard->id($request);
    invariant(
        $oldWasRevoked &&
            $supersededWasRevoked &&
            $latestId === 'guard-next' &&
            ($request->cookies['__Host-lara'] ?? null) ===
                (session_request($last)->cookies['__Host-lara'] ?? null),
        'Commit publishes the last cookies and revokes superseded sessions',
    );
    $liveCookies = $request->cookies;
    $liveVersion = $request->sessionAuthVersion();
    try {
        await $db->transaction(async $tx ==> {
            await (new Hacklar\BrowserAuth($tx))->logout($request);
            invariant(
                $request->cookies === $liveCookies &&
                    $request->sessionAuthVersion() === $liveVersion &&
                    $request->user<SessionTestUser>()?->id === 'guard-next',
                'Staged logout does not clear the signed-in request',
            );
            throw new \RuntimeException('rollback logout');
        });
    } catch (\RuntimeException $error) {
        invariant(
            $error->getMessage() === 'rollback logout',
            'The logout was rolled back',
        );
    }
    $afterRollback = await $guard->id(session_request($last));
    invariant(
        $afterRollback === 'guard-next' &&
            $request->cookies === $liveCookies &&
            $request->sessionAuthVersion() === $liveVersion,
        'Rolling back logout keeps the request and the persisted session active',
    );
    $reissued = await $db->transaction(async $_ ==> {
        await $guard->logout($request);
        return await $guard->login(
            $request,
            new SessionTestUser('guard-customer'),
        );
    });
    invariant(
        $store->get('fixture') is null &&
            $store->getId() !== $cookieSession &&
            $request->user<SessionTestUser>()?->id === 'guard-customer' &&
            $request->cookies === session_request($reissued)->cookies,
        'A committed logout clears application session data before the new login binds',
    );
    await $guard->logout($request);
}

async function auth_manager_contract(Connection $db): Awaitable<void> {
    $browser = new Hacklar\BrowserAuth($db);
    $auth = new \Illuminate\Auth\AuthManager<SessionTestUser>(
        'web',
        dict[
            'web' => shape('driver' => 'browser'),
            'api' => shape('driver' => 'header', 'provider' => 'staff'),
            'other' => shape('driver' => 'unavailable'),
        ],
        dict['customers' => 'fixture', 'staff' => 'fixture'],
        'customers',
    );
    $providerNames = new \HH\Lib\Ref(vec[]);
    $callbackCalls = new \HH\Lib\Ref(0);
    $auth = $auth->provider('fixture', $name ==> {
        $providerNames->value[] = $name;
        return new SessionTestUserProvider();
    })
        ->extend('browser', ($_name, $provider) ==> {
            invariant(
                $provider is nonnull,
                'The browser guard requires a provider',
            );
            return \Illuminate\Auth\SessionGuard::withProvider<SessionTestUser>(
                $browser,
                $provider,
                $user ==> $user->id,
            );
        })
        ->viaRequest(
            'header',
            async ($request, $provider) ==> {
                $callbackCalls->value++;
                $id = $request->header('X-User');
                if ($id is null || $provider is null) return null;
                await \HH\Asio\usleep(1000);
                return await $provider->retrieveById($id);
            },
            $user ==> $user->id,
        );
    invariant(!$auth->hasResolvedGuards(), 'Guard instances start unresolved');

    $gate =
        new \Illuminate\Auth\Middleware\Authenticate($auth, $_ ==> '/sign-in');
    $inspect = async (Request $request) ==> {
        $user = await ($auth->userResolver())($request, null);
        invariant(
            $user is nonnull &&
                $request->user<SessionTestUser>()?->id === $user->id,
            'The selected guard and typed request user agree',
        );
        return Response::json(shape(
            'guard' => $auth->getDefaultDriver($request),
            'user' => $user->id,
            'csrf' => $request->csrfToken,
        ));
    };
    $app = \Illuminate\Foundation\Application::configure()
        ->withRouting(($routes, $_) ==> {
            $routes
                ->get('/first', $inspect)
                ->middleware(
                    ($r, $next) ==> $gate->handle($r, $next, 'api', 'web'),
                );
            $routes
                ->get('/default', $inspect)
                ->middleware(($r, $next) ==> $gate->handle($r, $next));
            $routes
                ->get('/restore', $inspect)
                ->middleware(async ($r, $next) ==> {
                    $web = await $auth->guard('web')->check($r);
                    $api = await $auth->guard('api')->check($r);
                    invariant(
                        $web && $api,
                        'Both guards resolved before selecting the browser guard',
                    );
                    return await $gate->handle($r, $next, 'web', 'api');
                });
        })
        ->create();

    $issued = await $browser->login(new Request('GET', '/'), 'guard-customer');
    $cookies = session_response_cookies($issued);
    $csrf = (
        (new \Illuminate\Testing\TestResponse($issued))->json() as dict<_, _>
    )['csrf'] ??
        null;
    $headers = dict['x-user' => 'guard-next'];
    $apiRequest = new Request('GET', '/first', '', $headers, $cookies);
    $webRequest = new Request('GET', '/first', '', dict[], $cookies);
    concurrent {
        $apiResponse = await $app->handle($apiRequest);
        $webResponse = await $app->handle($webRequest);
    }
    $api = (
        (new \Illuminate\Testing\TestResponse($apiResponse))->json()
            as dict<_, _>
    );
    $web = (
        (new \Illuminate\Testing\TestResponse($webResponse))->json()
            as dict<_, _>
    );
    invariant(
        $api ===
            dict['guard' => 'api', 'user' => 'guard-next', 'csrf' => null] &&
            $web ===
                dict[
                    'guard' => 'web',
                    'user' => 'guard-customer',
                    'csrf' => $csrf,
                ] &&
            $auth->getDefaultDriver() === 'web' &&
            $callbackCalls->value === 2,
        'Concurrent requests use independent named defaults and resolve each callback once',
    );
    $reselected = (
        (
            new \Illuminate\Testing\TestResponse(
                await $app->handle(
                    new Request('GET', '/restore', '', $headers, $cookies),
                ),
            )
        )->json() as dict<_, _>
    );
    invariant(
        $reselected === $web,
        'Selecting the previously cached browser guard restores its typed user and CSRF token',
    );
    $default = (
        (
            new \Illuminate\Testing\TestResponse(
                await $app->handle(
                    new Request('GET', '/default', '', $headers, $cookies),
                ),
            )
        )->json() as dict<_, _>
    );
    invariant(
        $default === $web &&
            $auth->hasResolvedGuards() &&
            $providerNames->value === vec['staff', 'customers'],
        'No-argument middleware uses the configured default and resolves each named provider once',
    );

    $html = await $app->handle(
        new Request('GET', '/first', '', dict['accept' => 'text/html']),
    );
    $json = await $app->handle(
        new Request('GET', '/first', '', dict['accept' => 'application/json']),
    );
    invariant(
        $html->status === 303 &&
            ($html->headers['Location'] ?? null) === '/sign-in' &&
            $json->status === 401,
        'Unauthenticated browser requests redirect and JSON requests receive 401',
    );
    $configured = (new \Illuminate\Foundation\Configuration\Middleware())
        ->redirectGuestsTo($request ==> '/login?from='.$request->path());
    $fallback = new \Illuminate\Auth\Middleware\Authenticate($auth);
    $guardedRequest =
        new Request('GET', '/private', '', dict['accept' => 'text/html']);
    $redirect = null;
    try {
        await (
            $fallback->using('api')
        )($guardedRequest, async $_ ==> new Response('unreachable', 200));
    } catch (\Illuminate\Auth\AuthenticationException $e) {
        $redirect = $e->redirectTo($guardedRequest);
    }
    $passed = await ($fallback->using('api'))(
        new Request('GET', '/private', '', $headers),
        async $_ ==> new Response('reached', 200),
    );
    $reset = $configured->redirectGuestsTo(null);
    invariant(
        $reset === $configured &&
            $redirect === '/login?from=private' &&
            $passed->body === 'reached',
        'Guard-specific middleware falls back to the shared redirect callback',
    );
    $guestOnly =
        new \Illuminate\Auth\Middleware\RedirectIfAuthenticated($auth, null);
    $signedIn = await ($guestOnly->using('api', 'web'))(
        new Request('GET', '/login', '', $headers),
        async $_ ==> new Response('unreachable', 200),
    );
    $guest = await ($guestOnly->using('api'))(
        new Request('GET', '/login', '', dict[]),
        async $_ ==> new Response('login form', 200),
    );
    invariant(
        $signedIn->status === 302 &&
            ($signedIn->headers['Location'] ?? null) === '/' &&
            $guest->body === 'login form',
        'Signed-in users are sent away from guest-only routes',
    );
    $routes = new \Illuminate\Routing\Router();
    $routes->get('/home', async $_ ==> new Response('home', 200));
    $byUri =
        new \Illuminate\Auth\Middleware\RedirectIfAuthenticated($auth, $routes);
    $toHome = await ($byUri->using('api'))(
        new Request('GET', '/login', '', $headers),
        async $_ ==> new Response('unreachable', 200),
    );
    $routes->get('/panel', async $_ ==> new Response('panel', 200))
        ->name('dashboard');
    $toDashboard = await ($byUri->using('api'))(
        new Request('GET', '/login', '', $headers),
        async $_ ==> new Response('unreachable', 200),
    );
    invariant(
        ($toHome->headers['Location'] ?? null) === '/home' &&
            ($toDashboard->headers['Location'] ?? null) === '/panel',
        'The default destination prefers named routes, then known paths',
    );
    $redirects = (new \Illuminate\Foundation\Configuration\Middleware())
        ->redirectTo(
            $_ ==> '/guest',
            $request ==> '/back?from='.$request->path(),
        );
    $custom = await ($byUri->using('api'))(
        new Request('GET', '/login', '', $headers),
        async $_ ==> new Response('unreachable', 200),
    );
    $usersOnly = $redirects->redirectUsersTo($_ ==> '/account');
    $account = await ($guestOnly->using('api'))(
        new Request('GET', '/login', '', $headers),
        async $_ ==> new Response('unreachable', 200),
    );
    $guardedRequest =
        new Request('GET', '/private', '', dict['accept' => 'text/html']);
    $redirect = null;
    try {
        await (
            $fallback->using('api')
        )($guardedRequest, async $_ ==> new Response('unreachable', 200));
    } catch (\Illuminate\Auth\AuthenticationException $e) {
        $redirect = $e->redirectTo($guardedRequest);
    }
    \Illuminate\Auth\Middleware\RedirectIfAuthenticated::redirectUsing(null);
    $configured->redirectGuestsTo(null);
    invariant(
        $usersOnly === $redirects &&
            ($custom->headers['Location'] ?? null) === '/back?from=login' &&
            ($account->headers['Location'] ?? null) === '/account' &&
            $redirect === '/guest',
        'Middleware configuration sets both guest and user redirects',
    );
    $verify = new \Illuminate\Auth\Middleware\EnsureEmailIsVerified(
        async $_ ==> false,
        '/verify',
    );
    $unverified =
        new Request('GET', '/account', '', dict['accept' => 'text/html']);
    $unverified->setRequestUser('guard-customer', null);
    $notice = await (
        $verify->redirectTo('/verify/other')
    )($unverified, async $_ ==> new Response('unreachable', 200));
    invariant(
        ($notice->headers['Location'] ?? null) === '/verify/other',
        'The verified-email middleware can redirect to another notice',
    );

    foreach (vec['missing', 'other'] as $name) {
        try {
            $auth->guard($name);
            invariant_violation(
                'Invalid guard configuration must fail resolution',
            );
        } catch (\InvalidArgumentException $error) {
            invariant(
                Str\contains($error->getMessage(), $name),
                'Resolution identifies the guard',
            );
        }
    }
    $auth->setDefaultDriver('api');
    invariant(
        $auth->guard() === $auth->guard('api'),
        'Configuration can set the baseline default',
    );
    $previous = $auth->guard();
    $empty = !$auth->forgetGuards()->hasResolvedGuards();
    invariant(
        $empty && $auth->guard() !== $previous,
        'Forgetting resolved guards leaves driver registration intact',
    );
    $resolver = $auth->resolveUsersUsing(async ($_request, $name) ==> {
        return $name is null ? null : new SessionTestUser($name);
    })
        ->userResolver();
    $custom = await $resolver(new Request('GET', '/'), 'override');
    invariant(
        $custom?->id === 'override',
        'The factory exposes its replaceable typed resolver',
    );

    $callback = new Hacklar\RequestUserGuard<SessionTestUser>(
        async $request ==> {
            $id = $request->header('X-User');
            return $id is null ? null : new SessionTestUser($id);
        },
        $user ==> $user->id,
    );
    $direct = new Request('GET', '/', '', $headers);
    $valid = await $callback->validateRequest($direct);
    $password = await $callback->validate(
        dict['id' => 'guard-next', 'password' => 'test-password'],
    );
    $guest = await $callback->guest(new Request('GET', '/'));
    invariant(
        $valid &&
            !$password &&
            $guest &&
            $direct->principal is null &&
            !$callback->hasUser($direct),
        'Validation never installs an identity',
    );
    await $callback->setUser($direct, new SessionTestUser('assigned'));
    $assigned = await $callback->user($direct);
    $assignedId = await $callback->id($direct);
    invariant(
        $assigned?->id === 'assigned' &&
            $callback->hasUser($direct) &&
            $direct->principal === 'assigned' &&
            $assignedId === 'assigned',
        'One guard can install a user for just this request',
    );
}

async function auth_lifecycle_events_contract(Connection $db): Awaitable<void> {
    $guard = \Illuminate\Auth\SessionGuard::withProvider<SessionTestUser>(
        new Hacklar\BrowserAuth($db),
        new SessionTestUserProvider(),
        $user ==> $user->id,
        '/sign-in',
        'members',
    );
    $events = new \Illuminate\Events\Dispatcher<
        \Illuminate\Auth\SessionGuardEvent<SessionTestUser>,
    >();
    $seen = new \HH\Lib\Ref(vec[]);
    $observed = new \HH\Lib\Ref<?Request>(null);
    $guard->setDispatcher($events);
    $events->listen(async $event ==> {
        if ($event is \Illuminate\Auth\Events\Attempting) {
            invariant(
                $event->guard === 'members',
                'Listeners receive the configured guard name',
            );
            $id = $event->credentials['id'] ?? '';
            $seen->value[] = tuple('attempt', $id, $event->remember);
        } else if ($event is \Illuminate\Auth\Events\Validated<_>) {
            invariant(
                $event->guard === 'members',
                'Listeners receive the configured guard name',
            );
            $seen->value[] = tuple('validated', $event->user->id, false);
        } else if ($event is \Illuminate\Auth\Events\Failed<_>) {
            invariant(
                $event->guard === 'members',
                'Listeners receive the configured guard name',
            );
            invariant(
                isset($event->credentials['password']),
                'Failed carries the attempted credentials',
            );
            $seen->value[] = tuple('failed', $event->user?->id, false);
        } else if ($event is \Illuminate\Auth\Events\Login<_>) {
            invariant(
                $event->guard === 'members',
                'Listeners receive the configured guard name',
            );
            $request = $observed->value;
            if ($request is nonnull)
                invariant(
                    $request->user<SessionTestUser>()?->id ===
                        $event->user->id &&
                        $request->csrfToken is nonnull,
                    'Login listeners see the published browser user and CSRF token',
                );
            $seen->value[] = tuple('login', $event->user->id, $event->remember);
        } else if ($event is \Illuminate\Auth\Events\Authenticated<_>) {
            invariant(
                $event->guard === 'members',
                'Listeners receive the configured guard name',
            );
            $request = $observed->value;
            if ($request is nonnull) {
                $resolved = await $guard->user($request);
                invariant(
                    $resolved?->id === $event->user->id,
                    'Authenticated listeners can resolve the current user without deadlocking',
                );
            }
            $seen->value[] = tuple('authenticated', $event->user->id, false);
        } else {
            invariant(
                $event->guard === 'members',
                'Logout uses the configured guard',
            );
            $request = $observed->value;
            if ($request is nonnull)
                invariant(
                    $request->user<SessionTestUser>() is null &&
                        $request->csrfToken is null,
                    'Logout listeners see cleared request auth',
                );
            $seen->value[] = tuple('logout', $event->user?->id, false);
        }
    });

    $id = 'guard-customer';
    $valid = dict['id' => $id, 'password' => 'test-password'];
    $invalid = dict['id' => $id, 'password' => 'wrong'];
    $validated = await $guard->validate($valid);
    invariant(
        $validated && $seen->value === vec[tuple('validated', $id, false)],
        'Password validation emits Validated without an authentication attempt',
    );
    $seen->value = vec[];
    $request = new Request('GET', '/auth');
    $failed = await $guard->attempt($request, $invalid, true);
    $missing = await $guard->attempt(
        $request,
        dict['id' => 'missing', 'password' => 'wrong'],
    );
    $denied = await $guard->attemptWhen(
        $request,
        $valid,
        async $user ==> {
            $seen->value[] = tuple('condition', $user->id, false);
            return false;
        },
    );
    invariant(
        $failed is null &&
            $missing is null &&
            $denied is null &&
            $seen->value ===
                vec[
                    tuple('attempt', $id, true),
                    tuple('failed', $id, false),
                    tuple('attempt', 'missing', false),
                    tuple('failed', null, false),
                    tuple('attempt', $id, false),
                    tuple('validated', $id, false),
                    tuple('condition', $id, false),
                    tuple('failed', $id, false),
                ],
        'Failed events use the attempted user and keep their order relative to validation',
    );

    $seen->value = vec[];
    $once = await $guard->once($request, $valid);
    $onceUser = await $guard->user($request);
    invariant(
        $once &&
            $onceUser?->id === $id &&
            $seen->value ===
                vec[
                    tuple('attempt', $id, false),
                    tuple('validated', $id, false),
                    tuple('authenticated', $id, false),
                ],
        'One-shot login emits Authenticated without a persistent Login event',
    );

    $seen->value = vec[];
    $browser = new Request('GET', '/auth');
    $observed->value = $browser;
    try {
        await $db->transaction(async $_ ==> {
            await $guard->login($browser, new SessionTestUser($id), true);
            invariant(
                $seen->value === vec[],
                'Persistent events are deferred inside a transaction',
            );
            throw new \RuntimeException('rollback auth events');
        });
    } catch (\RuntimeException $error) {
        invariant(
            $error->getMessage() === 'rollback auth events',
            'Test aborted the transaction',
        );
    }
    invariant(
        $seen->value === vec[] &&
            $browser->cookies === dict[] &&
            $browser->user<SessionTestUser>() is null,
        'Rolled-back login emits no persistent events',
    );

    $response = await $db->transaction(async $_ ==> {
        await $guard->login($browser, new SessionTestUser('guard-next'));
        $latest = await $guard->login($browser, new SessionTestUser($id), true);
        invariant(
            $seen->value === vec[],
            'Superseded state stays private until commit',
        );
        return $latest;
    });
    invariant(
        $seen->value ===
            vec[tuple('login', $id, true), tuple('authenticated', $id, false)],
        'Only the final committed rotation emits Login and Authenticated',
    );

    $seen->value = vec[];
    $cookies = session_response_cookies($response);
    $read = new Request('GET', '/auth', '', dict[], $cookies);
    $observed->value = $read;
    concurrent {
        $first = await $guard->user($read);
        $second = await $guard->user($read);
    }
    invariant(
        $first?->id === $id &&
            $second?->id === $id &&
            $seen->value === vec[tuple('authenticated', $id, false)],
        'Concurrent reads of a browser session emit Authenticated once',
    );

    $seen->value = vec[];
    try {
        await $db->transaction(async $_ ==> {
            await $guard->logout($read);
            invariant($seen->value === vec[], 'Logout waits for outer commit');
            throw new \RuntimeException('rollback logout event');
        });
    } catch (\RuntimeException $error) {
        invariant(
            $error->getMessage() === 'rollback logout event',
            'Test rejected the logout',
        );
    }
    invariant(
        $seen->value === vec[] && $read->user<SessionTestUser>()?->id === $id,
        'A rolled-back logout leaves the request user and emits no Logout',
    );

    $token = $cookies['__Host-lara'] ?? '';
    await $db->execute(
        Hacklar\Sql::raw('UPDATE lara_sessions SET expires = 1 WHERE id = ')
            ->then(Hacklar\Sql::value(\hash('sha256', $token) as string)),
    );
    $recall = new Request('GET', '/auth', '', dict[], $cookies);
    $observed->value = $recall;
    $remember = new Hacklar\RememberLogin($db);
    await $remember->handle($recall, async $request ==> {
        $restored = await $guard->viaRemember($request);
        invariant($restored, 'Remember cookie restores the session');
        return new Response('', 204);
    });
    invariant(
        $seen->value === vec[tuple('login', $id, true)],
        'Remember restoration emits a remembered Login without a second Authenticated event',
    );
    await $guard->logout($recall);
    invariant(
        $seen->value ===
            vec[tuple('login', $id, true), tuple('logout', $id, false)],
        'Committed logout dispatches the previous typed user',
    );
}

async function database_auth_provider_contract(
    Connection $db,
): Awaitable<void> {
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE fixture_auth_users ('.
        'account_id INTEGER PRIMARY KEY, login VARCHAR(100) NOT NULL, '.
        'tenant VARCHAR(100) NOT NULL, password_digest VARCHAR(255) NULL)',
    ));
    $previousHasher = new \Illuminate\Hashing\BcryptHasher(dict['rounds' => 4]);
    $hasher = new \Illuminate\Hashing\BcryptHasher(dict['rounds' => 5]);
    $oldHash = $previousHasher->make('test-password');
    await Hacklar\Writes::insert($db, 'fixture_auth_users', vec[
        dict[
            'account_id' => 42,
            'login' => 'ada',
            'tenant' => 'alpha',
            'password_digest' => $oldHash,
        ],
        dict[
            'account_id' => 43,
            'login' => 'ada',
            'tenant' => 'beta',
            'password_digest' => $previousHasher->make('other-password'),
        ],
        dict[
            'account_id' => 44,
            'login' => 'unlinked',
            'tenant' => 'alpha',
            'password_digest' => null,
        ],
    ]);
    $events = new \Illuminate\Events\Dispatcher<
        \Illuminate\Auth\SessionGuardEvent<\Illuminate\Auth\GenericUser>,
    >();
    $loggedIn = new \HH\Lib\Ref(vec[]);
    $events->listen(async $event ==> {
        if ($event is \Illuminate\Auth\Events\Login<_>)
            $loggedIn->value[] = tuple(
                $event->guard,
                $event->user->getAuthIdentifier(),
                $event->remember,
            );
    });
    $auth = \Illuminate\Auth\AuthManager::database(
        $db,
        $hasher,
        'members',
        dict[
            'members' => shape('driver' => 'session', 'login' => null),
            'unknown-provider' =>
                shape('driver' => 'session', 'provider' => 'missing'),
        ],
        dict[
            'accounts' => shape(
                'table' => 'fixture_auth_users',
                'identifier' => 'account_id',
                'password' => 'password_digest',
                'lookup' => keyset['account_id', 'login', 'tenant'],
            ),
        ],
        'accounts',
        $events,
    );
    $provider = $auth->createUserProvider() as nonnull;
    $oldUser = await $provider->retrieveById('42');
    $noncanonical = await $provider->retrieveById('042');
    $unknown = await $provider->retrieveByCredentials(
        dict['login' => 'ada', 'tenant' => 'alpha', 'unsupported' => 'present'],
    );
    $ambiguous = await $provider->retrieveByCredentials(dict['login' => 'ada']);
    $passwordOnly = await $provider->retrieveByCredentials(
        dict['password' => 'test-password'],
    );
    $passless = await $provider->retrieveById('44');
    invariant(
        $oldUser is nonnull &&
            $oldUser->getAuthIdentifierName() === 'account_id' &&
            $oldUser->getAuthPasswordName() === 'password_digest' &&
            $oldUser->getAuthPassword() === $oldHash &&
            $oldUser->getAttribute('tenant') === 'alpha' &&
            $noncanonical is null &&
            $unknown is null &&
            $ambiguous is null &&
            $passwordOnly is null &&
            $passless is nonnull,
        'The database provider maps configured columns and rejects unsafe or ambiguous lookup criteria',
    );
    $valid = dict[
        'login' => 'ada',
        'tenant' => 'alpha',
        'password' => 'test-password',
    ];
    $unlinked = await $provider->validateCredentials($passless, $valid);
    invariant(
        !$unlinked,
        'A user with no password hash cannot validate a password',
    );
    try {
        $auth->sessionGuard('unknown-provider');
        invariant_violation(
            'The built-in session guard requires a configured provider',
        );
    } catch (\InvalidArgumentException $error) {
        invariant(
            Str\contains($error->getMessage(), 'requires a user provider'),
            'Missing guard provider is reported',
        );
    }

    $app = \Illuminate\Foundation\Application::configure()
        ->withRouting(($routes, $_) ==> {
            $routes->addRoute(
                Hacklar\Method::POST,
                '/session',
                async $request ==> {
                    $body = $request->array();
                    $response = await $auth->sessionGuard('members', $request)
                        ->attempt(
                            $request,
                            dict[
                                'login' => ($body['login'] ?? '') as string,
                                'tenant' => ($body['tenant'] ?? '') as string,
                                'password' => ($body['password'] ?? '')
                                    as string,
                            ],
                            true,
                        );
                    return $response ?? new Response('', 401);
                },
            );
            $routes->get('/profile', async $request ==> {
                $user = $request->user<\Illuminate\Auth\GenericUser>()
                    as nonnull;
                return Response::json(shape(
                    'id' => $user->getAuthIdentifier(),
                    'tenant' => $user->getAttribute('tenant'),
                ));
            })
                ->middleware(
                    ($request, $next) ==>
                        $auth->sessionGuard()->authenticate($request, $next),
                );
            $routes->addRoute(
                Hacklar\Method::POST,
                '/session/logout',
                $request ==> $auth->sessionGuard()->logout($request),
            );
        })
        ->create();

    $send = ($tenant, $password) ==> $app->handle(new Request(
        'POST',
        '/session',
        \json_encode(dict[
            'login' => 'ada',
            'tenant' => $tenant,
            'password' => $password,
        ]) as string,
        dict['Content-Type' => 'application/json'],
    ));
    $wrongTenant = await $send('beta', 'test-password');
    $wrongPassword = await $send('alpha', 'wrong');
    invariant(
        $wrongTenant->status === 401 &&
            $wrongPassword->status === 401 &&
            !isset($wrongTenant->headers['Set-Cookie']) &&
            $loggedIn->value === vec[],
        'Invalid tenant or password cannot issue a browser session',
    );
    $login = await $send('alpha', 'test-password');
    invariant(
        $login->status === 200,
        'The built-in session driver accepts valid credentials',
    );
    $cookies = session_response_cookies($login);
    $csrf = (
        (
            (new \Illuminate\Testing\TestResponse($login))->json() as dict<_, _>
        )['csrf'] ??
        null
    ) as string;
    invariant(
        isset(
            $cookies['__Host-lara'],
            $cookies[Hacklar\RememberLogin::COOKIE]
        ) &&
            $loggedIn->value === vec[tuple('members', '42', true)],
        'Login uses the existing browser cookies and the configured named-guard dispatcher',
    );
    $profile = await $app->handle(
        new Request('GET', '/profile', '', dict[], $cookies),
    );
    invariant(
        (
            (new \Illuminate\Testing\TestResponse($profile))->json()
                as dict<_, _>
        ) ===
            dict['id' => '42', 'tenant' => 'alpha'],
        'The next HTTP request restores a typed user through the configured database provider',
    );
    $updated = await $provider->retrieveById('42');
    $newHash = $updated?->getAuthPassword();
    invariant(
        $newHash is nonnull &&
            $newHash !== $oldHash &&
            $hasher->check('test-password', $newHash) &&
            !$hasher->needsRehash($newHash),
        'The typed provider upgrades the stored password hash on a successful login',
    );
    try {
        await $provider->rehashPasswordIfRequired($oldUser, $valid, true);
        invariant_violation('A stale password rehash must fail closed');
    } catch (Hacklar\HttpError $error) {
        invariant(
            $error->status === 401,
            'A concurrent password change rejects the stale update',
        );
    }
    $after = await $provider->retrieveById('42');
    invariant(
        $after?->getAuthPassword() === $newHash,
        'Stale rehash cannot overwrite a newer hash',
    );

    $logout = await $app->handle(new Request(
        'POST',
        '/session/logout',
        '',
        dict['x-csrf-token' => $csrf],
        $cookies,
    ));
    $guest = await $app->handle(new Request(
        'GET',
        '/profile',
        '',
        dict['accept' => 'text/html'],
        $cookies,
    ));
    invariant(
        $logout->status === 204 &&
            $guest->status === 401 &&
            !isset($guest->headers['Location']),
        'Logout revokes the database-backed session and the guard can disable HTML redirects',
    );
}

async function eloquent_auth_provider_contract(
    Connection $db,
): Awaitable<void> {
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE users ('.
        'id BIGINT PRIMARY KEY, name VARCHAR(120) NOT NULL, '.
        'email VARCHAR(190) NOT NULL, bio TEXT, score INTEGER NOT NULL)',
    ));
    $oldHasher = new \Illuminate\Hashing\BcryptHasher(dict['rounds' => 4]);
    $hasher = new \Illuminate\Hashing\BcryptHasher(dict['rounds' => 5]);
    $oldHash = $oldHasher->make('fixture-password');
    await Hacklar\Writes::insert($db, 'users', vec[
        dict[
            'id' => 141,
            'name' => $oldHash,
            'email' => 'member@example.test',
            'bio' => 'stored',
            'score' => 1,
        ],
        dict[
            'id' => 142,
            'name' => $oldHash,
            'email' => 'member@example.test',
            'bio' => 'in another tenant',
            'score' => 2,
        ],
        dict[
            'id' => 143,
            'name' => $oldHash,
            'email' => 'inactive@example.test',
            'bio' => null,
            'score' => 0,
        ],
        dict[
            'id' => 144,
            'name' => $oldHash,
            'email' => 'rehash@example.test',
            'bio' => 'original',
            'score' => 1,
        ],
        dict[
            'id' => 145,
            'name' => $oldHash,
            'email' => 'rollback@example.test',
            'bio' => null,
            'score' => 1,
        ],
    ]);

    $config = shape(
        'query' => (Hacklar\Executor $connection) ==>
            \App\Models\Users::query($connection),
        'password' => \App\Models\UsersFields::name,
        'lookup' =>
            vec[\App\Models\UsersFields::email, \App\Models\UsersFields::score],
    );
    $provider =
        new \Illuminate\Auth\EloquentUserProvider($db, $oldHasher, $config);
    $provider->setHasher($hasher)
        ->withQuery($builder ==> {
            $builder->where(#score, 1);
        });
    invariant(
        $provider->getModel() === nameof \App\Models\Users &&
            !$provider->createModel()->exists &&
            $provider->getQueryCallback() is nonnull,
        'Configured provider exposes its model and query callback',
    );
    $outside = await $provider->retrieveById('142');
    invariant(
        $provider->withQuery()->getQueryCallback() is null,
        'The provider clears its query callback',
    );
    $unscoped = await $provider->retrieveById('142');
    invariant(
        $outside?->id is null && $unscoped?->id === 142,
        'A query callback narrows ID lookup and can be cleared',
    );

    $credential = dict[
        'email' => 'rehash@example.test',
        'password' => 'fixture-password',
    ];
    $current = await $provider->retrieveByCredentials($credential);
    $stale = await $provider->retrieveByCredentials($credential);
    invariant(
        $current is nonnull && $stale is nonnull,
        'Independent hydrated users match their credentials',
    );
    $current->bio = 'unsaved local edit';
    await $provider->rehashPasswordIfRequired($current, $credential, false);
    $newHash = $current->name;
    $row = await $provider->retrieveById('144');
    invariant(
        $newHash !== $oldHash &&
            $row?->name === $newHash &&
            $row?->bio === 'original' &&
            $current->bio === 'unsaved local edit' &&
            $current->isDirty('bio') &&
            !$current->isDirty('name'),
        'A password upgrade synchronizes only the stored fields and preserves dirty model properties',
    );
    await $current->save();
    $row = await $provider->retrieveById('144');
    invariant(
        $row?->name === $newHash && $row?->bio === 'unsaved local edit',
        'A subsequent whole-row save retains the upgraded password',
    );
    try {
        await $provider->rehashPasswordIfRequired($stale, $credential, true);
        invariant_violation('The compare-and-swap must reject the stale model');
    } catch (Hacklar\HttpError $error) {
        invariant(
            $error->status === 401,
            'The Eloquent provider rejects stale credentials',
        );
    }
    $after = await $provider->retrieveById('144');
    invariant(
        $after?->name === $newHash,
        'The stale credential cannot overwrite a newer password hash',
    );

    $rollback = await $provider->retrieveById('145') as nonnull;
    try {
        await $db->transaction(async $_ ==> {
            await $provider->rehashPasswordIfRequired(
                $rollback,
                dict['password' => 'fixture-password'],
                true,
            );
            invariant(
                $rollback->name === $oldHash,
                'An ambient rehash leaves the model unchanged until commit',
            );
            throw new \RuntimeException('rollback password upgrade');
        });
    } catch (\RuntimeException $error) {
        invariant(
            $error->getMessage() === 'rollback password upgrade',
            'The fixture aborted its password write',
        );
    }
    $rolledBack = await $provider->retrieveById('145');
    invariant(
        $rollback->name === $oldHash && $rolledBack?->name === $oldHash,
        'Outer rollback preserves both the stored hash and the model snapshot',
    );

    $special = new \App\Models\Secrets($db);
    $special->exists = true;
    $special->setRawAttributes(dict['secret_key' => 'stored-non-id-key'], true);
    $special->secret_key = 'unsaved-key-edit';
    invariant(
        \Illuminate\Auth\EloquentUserProvider::identifier($special) ===
            'stored-non-id-key',
        'A user identifier comes from the original persisted key instead of a mutable property',
    );

    $previousScopes = \App\Models\Users::getAllGlobalScopes();
    \App\Models\Users::addGlobalScope('fixture-active-members', $query ==> {
        $query->where(#score, 0, Hacklar\Comparison::GT);
    });
    try {
        $events = new \Illuminate\Events\Dispatcher<
            \Illuminate\Auth\SessionGuardEvent<\App\Models\Users>,
        >();
        $auth = (
            new \Illuminate\Auth\AuthManager<\App\Models\Users>(
                'members',
                dict['members' => shape('driver' => 'session')],
                dict[],
                'accounts',
            )
        )->withEloquentProviders(
            $db,
            $hasher,
            dict['accounts' => $config],
            $events,
        );
        $auth = $auth->withEloquentProviders(
            $db,
            $hasher,
            dict['other' => $config],
            $events,
        );
        $guard = $auth->sessionGuard();
        $invalid = await $guard->attempt(
            new Request('POST', '/authenticate'),
            dict[
                'email' => 'inactive@example.test',
                'password' => 'fixture-password',
            ],
        );
        $ambiguous = await $guard->attempt(
            new Request('POST', '/authenticate'),
            dict[
                'email' => 'member@example.test',
                'password' => 'fixture-password',
            ],
        );
        invariant(
            $invalid is null && $ambiguous is null,
            'Global scopes and ambiguity checks block invalid logins',
        );

        $login = await $guard->attempt(
            new Request('POST', '/authenticate'),
            dict[
                'email' => 'member@example.test',
                'score' => '1',
                'password' => 'fixture-password',
            ],
            true,
        );
        invariant(
            $login is nonnull,
            'The built-in Eloquent session driver logs in the scoped generated user',
        );
        $cookies = session_response_cookies($login);
        $request = new Request('GET', '/profile', '', dict[], $cookies);
        $response = await $guard->authenticate(
            $request,
            async $authenticated ==> {
                $user = $authenticated->user<\App\Models\Users>() as nonnull;
                return Response::json(
                    shape('id' => $user->id, 'email' => $user->email),
                );
            },
        );
        invariant(
            (
                (new \Illuminate\Testing\TestResponse($response))->json()
                    as dict<_, _>
            ) ===
                dict['id' => 141, 'email' => 'member@example.test'] &&
                isset($cookies[Hacklar\RememberLogin::COOKIE]),
            'The browser session restores the generated model and preserves remember storage',
        );

        await $db->execute(
            Hacklar\Sql::raw('UPDATE users SET score = 0 WHERE id = 141'),
        );
        $next = new Request('GET', '/profile', '', dict[], $cookies);
        $blocked = await $guard->user($next);
        invariant(
            $blocked is null && $next->principal is null,
            'Session restoration applies current Eloquent global scopes',
        );
        await $guard->logout($request);
    } finally {
        \App\Models\Users::setAllGlobalScopes($previousScopes);
    }
}

async function in_memory_session_handlers(): Awaitable<void> {
    $clock = new Hacklar\Clock('UTC', 100);
    $array = new \Illuminate\Session\ArraySessionHandler(1, $clock);
    $data = "bytes\x00value";
    await $array->write('short', $data);
    $clock->advance(30);
    await $array->write('long', $data);
    $clock->advance(30);
    invariant(
        await $array->read('short') === $data && $array->validateId('short'),
        'Array sessions retain the data through the expiration second',
    );
    $clock->advance(1);
    $expired = await $array->read('short');
    $retained = await $array->read('long');
    $collected = await $array->gc(60);
    invariant(
        $expired === '' &&
            $collected === 1 &&
            !$array->validateId('short') &&
            $retained === $data,
        'Array session collection removes only expired entries',
    );
    await $array->destroy('long');
    invariant(!$array->validateId('long'), 'Destroy removes an array session');
    await sessions_contract(new \Illuminate\Session\ArraySessionHandler(120));
    await session_flash_contract(
        new \Illuminate\Session\ArraySessionHandler(120),
    );

    $null = new \Illuminate\Session\NullSessionHandler();
    await $null->write('ignored', $data);
    await $null->destroy('ignored');
    $ignored = await $null->read('ignored');
    $nullCollected = await $null->gc(20);
    invariant(
        $null->validateId('ignored') && $ignored === '' && $nullCollected === 0,
        'The null handler accepts writes and retains no entries',
    );

    $middleware = new \Illuminate\Session\Middleware\StartSession($null);
    $first = await $middleware->handle(
        new \Illuminate\Http\Request('GET', '/'),
        async $request ==> {
            ($request->session as nonnull)->put('volatile', 7);
            return new \Illuminate\Http\Response('', 200);
        },
    );
    $second = await $middleware->handle(
        session_request($first),
        async $request ==> new \Illuminate\Http\Response(
            (string)($request->session as nonnull)->get('volatile', 'missing'),
            200,
        ),
    );
    invariant(
        $second->body === 'missing',
        'The null session resets between requests',
    );
}

async function session_serialization_and_lifecycle(): Awaitable<void> {
    $handler = new \Illuminate\Session\ArraySessionHandler(120);
    $session = new Store('browser_session', $handler);
    invariant(!$session->isStarted(), 'A constructed session has not started');
    invariant(await $session->start(), 'Starting a session loads its state');
    $id = $session->getId();
    $token = $session->token();
    invariant(
        $session->isStarted() &&
            $session->getName() === 'browser_session' &&
            $session->getHandler() === $handler &&
            $token is string &&
            $session->isValidId($id) &&
            !$session->isValidId('short'),
        'A started session exposes its name, handler, ID and token',
    );
    $session->put('profile', dict['name' => 'Ada', 'roles' => vec['admin']]);
    $first = new Response('', 200);
    await save_session($session, $first);
    invariant(!$session->isStarted(), 'Saving completes the session lifecycle');

    $request = session_request($first);
    $json = await Store::open(
        $handler,
        $request,
        'browser_session',
        Hacklar\SessionSerialization::JSON,
    );
    invariant(
        $json->id() === $id &&
            $json->token() === $token &&
            $json->get('profile.roles.0') === 'admin',
        'Changing the serializer retains an existing PHP session',
    );
    invariant(await $json->migrate(true), 'Migration succeeds');
    $intermediate = $json->id();
    invariant(
        $intermediate !== $id && $json->token() === $token,
        'Migration preserves the CSRF token',
    );
    await $json->regenerate(true);
    invariant(
        $json->id() !== $intermediate && $json->token() !== $token,
        'Regeneration replaces the CSRF token',
    );
    $json->put('broken', "\xff");
    $second = new Response('', 200);
    await save_session($json, $second);
    $saved = await $handler->read($json->id());
    invariant(
        !$handler->validateId($id) && Str\starts_with($saved, '{'),
        'Saving JSON after migrations leaves the original session destroyed',
    );
    $php = await Store::open(
        $handler,
        session_request($second),
        'browser_session',
    );
    invariant(
        $php->get('profile.name') === 'Ada' &&
            $php->get('broken') === "\u{FFFD}",
        'The PHP serializer also reads saved JSON, which substitutes invalid UTF-8',
    );
    await $php->invalidate();
    invariant(
        $php->all() === dict[] && $php->token() is null,
        'Invalidation flushes all values',
    );

    $revoked = await Store::open($handler, $request, 'browser_session');
    invariant(
        $revoked->id() !== $id && $revoked->token() is nonnull,
        'An unissued client ID is replaced and receives a new token',
    );
}

async function encrypted_session_middleware(): Awaitable<void> {
    $container = new \Illuminate\Container\Container();
    $oldKey = Str\repeat('o', 32);
    $old = new \Illuminate\Encryption\Encrypter($oldKey, 'aes-256-cbc');
    $container->instance<\Illuminate\Contracts\Encryption\Encrypter>($old);
    $manager = new \Illuminate\Session\SessionManager(
        $container,
        'array',
        null,
        shape(
            'cookie' => '__Host-test-session',
            'serialization' => Hacklar\SessionSerialization::JSON,
            'encrypt' => true,
        ),
    );
    $middleware = new StartSession($manager);
    $first = await $middleware->handle(
        new Request('GET', '/'),
        async $request ==> {
            $session = (
                $request->session as \Illuminate\Session\EncryptedStore
            );
            invariant(
                $session->getEncrypter() === $old &&
                    $session->getName() === '__Host-test-session',
                'Session middleware uses the configured encryption service and cookie',
            );
            $session->put('message', 'confidential session data');
            return new Response('', 200);
        },
    );
    $cookie = session_request($first);
    $id = ($cookie->cookies['__Host-test-session'] ?? null) as nonnull;
    $handler = $manager->driver();
    $entry = await $handler->read($id);
    $oldPlaintext = $old->decrypt($entry) as string;
    invariant(
        !Str\contains($entry, 'confidential') &&
            Str\contains(
                $oldPlaintext,
                '"message":"confidential session data"',
            ),
        'The handler stores authenticated ciphertext of the selected wire format',
    );
    $current = (
        new \Illuminate\Encryption\Encrypter(Str\repeat('n', 32), 'aes-256-cbc')
    )
        ->previousKeys(vec[$oldKey]);
    $container->instance<\Illuminate\Contracts\Encryption\Encrypter>($current);
    $read = async (Request $request) ==> new Response(
        (string)($request->session as nonnull)->get('message', 'empty'),
        200,
    );
    $rotated = await $middleware->handle($cookie, $read);
    $rotatedEntry = await $handler->read($id);
    $currentOnly = new \Illuminate\Encryption\Encrypter(
        Str\repeat('n', 32),
        'aes-256-cbc',
    );
    invariant(
        $rotated->body === 'confidential session data' &&
            $currentOnly->decrypt($rotatedEntry) === $oldPlaintext,
        'The encrypted store reads earlier keys and saves with the current key',
    );
    await $handler->write($id, $rotatedEntry.'tampered');
    $empty = await $middleware->handle(session_request($rotated), $read);
    invariant(
        $empty->body === 'empty',
        'Tampered ciphertext starts with empty data',
    );
}

function session_manager_selection(): void {
    $original = new \Illuminate\Container\Container();
    $replacement = new \Illuminate\Container\Container();
    $originalHandler = new \Illuminate\Session\NullSessionHandler();
    $replacementHandler = new \Illuminate\Session\ArraySessionHandler(120);
    $original->instance<SessionHandlerInterface>($originalHandler);
    $replacement->instance<SessionHandlerInterface>($replacementHandler);

    $manager = new \Illuminate\Session\SessionManager($original, 'array');
    $calls = new \HH\Lib\Ref(0);
    $manager->extend('custom', $services ==> {
        $calls->value++;
        return $services->get<SessionHandlerInterface>();
    });
    invariant(
        $manager->getDrivers() === dict[] &&
            $manager->getDefaultDriver() === 'array' &&
            $calls->value === 0,
        'A session manager stores factories without resolving handlers',
    );
    invariant(
        $manager->driver('') is \Illuminate\Session\ArraySessionHandler &&
            $manager->driver('null') is \Illuminate\Session\NullSessionHandler,
        'A session manager supplies its built-in drivers on demand',
    );
    $manager->setDefaultDriver('custom');
    invariant(
        \spl_object_hash($manager->driver()) ===
            \spl_object_hash($originalHandler) &&
            \spl_object_hash($manager->driver('custom')) ===
                \spl_object_hash($originalHandler) &&
            $calls->value === 1 &&
            \HH\Lib\Vec\keys($manager->getDrivers()) ===
                vec['array', 'null', 'custom'],
        'Selecting the same driver returns its cached handler',
    );
    $manager->setContainer($replacement);
    invariant(
        \spl_object_hash($manager->getContainer()) ===
            \spl_object_hash($replacement) &&
            \spl_object_hash($manager->driver()) ===
                \spl_object_hash($originalHandler),
        'Changing the container preserves existing driver instances',
    );
    $manager->forgetDrivers();
    invariant(
        $manager->getDrivers() === dict[] &&
            $manager->getDefaultDriver() === 'custom' &&
            \spl_object_hash($manager->driver()) ===
                \spl_object_hash($replacementHandler) &&
            $calls->value === 2,
        'Resetting cached drivers retains the default name and registered factories',
    );

    $manager->extend(
        'array',
        $_ ==> new \Illuminate\Session\NullSessionHandler(),
    );
    invariant(
        $manager->driver('array') is \Illuminate\Session\NullSessionHandler,
        'A custom creator may override an unresolved built-in driver',
    );
    try {
        $manager->driver('missing');
        invariant_violation('An unregistered session driver must fail');
    } catch (\InvalidArgumentException $error) {
        invariant(
            $error->getMessage() === 'Driver [missing] not supported.',
            'An unknown driver identifies the requested name',
        );
    }

    $manager->setDefaultDriver(null);
    try {
        $manager->driver();
        invariant_violation('A missing default session driver must fail');
    } catch (\InvalidArgumentException $error) {
        invariant(
            Str\starts_with(
                $error->getMessage(),
                'Unable to resolve NULL driver',
            ),
            'A missing default fails before trying to instantiate a driver',
        );
    }
    $manager->extend('recursive', $_ ==> $manager->driver('recursive'));
    try {
        $manager->driver('recursive');
        invariant_violation('A circular driver dependency must fail');
    } catch (\LogicException $error) {
        invariant(
            $error->getMessage() === 'Circular session driver [recursive].',
            'Circular driver creation is detected',
        );
    }
    $manager->extend(
        'recursive',
        $_ ==> new \Illuminate\Session\NullSessionHandler(),
    );
    invariant(
        $manager->driver('recursive') is \Illuminate\Session\NullSessionHandler,
        'A failed driver resolution leaves the registry ready for another attempt',
    );
}

async function session_manager_application(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $app = \App\application($db);
    $manager = $app->get<\Illuminate\Session\SessionManager>();
    invariant(
        $manager->getDefaultDriver() ===
            \App\setting('SESSION_DRIVER', 'database') &&
            $manager->getDrivers() === dict[] &&
            $manager->driver('database')
                is \Illuminate\Session\DatabaseSessionHandler,
        'The ordinary application registers its configured default and database factory lazily',
    );

    $path = '/account/test-session-driver';
    $app->withRouting(($router, $_services) ==> {
        $router->get($path, async $request ==> {
            $session = $request->session as nonnull;
            $count = ($session->get('count', 0) as int) + 1;
            $session->put('count', $count);
            return new \Illuminate\Http\Response((string)$count, 200);
        });
    });
    $manager->setDefaultDriver('array');
    $first = await $app->handle(new \Illuminate\Http\Request('GET', $path));
    $secondRequest = session_request($first);
    $secondRequest->path = $path;
    $second = await $app->handle($secondRequest);
    invariant(
        $first->body === '1' && $second->body === '2',
        'Separate middleware requests share their selected cached array handler',
    );

    $manager->setDefaultDriver('null');
    $nullRequest = session_request($second);
    $nullRequest->path = $path;
    $discarded = await $app->handle($nullRequest);
    $manager->setDefaultDriver('array');
    $reopened = await $app->handle($secondRequest);
    $manager->forgetDrivers();
    $reset = await $app->handle($secondRequest);
    invariant(
        $discarded->body === '1' &&
            $reopened->body === '3' &&
            $reset->body === '1',
        'Middleware observes default driver changes and cache resets between requests',
    );
}

async function session_blocking_contract(
    \Illuminate\Cache\Repository $cache,
    SessionHandlerInterface $handler,
): Awaitable<void> {
    $manager = (
        new \Illuminate\Session\SessionManager(
            new \Illuminate\Container\Container(),
            'fixture',
            null,
            shape('block_store' => 'test-locks'),
        )
    )->extend('fixture', $_ ==> $handler);
    $resolve = (?string $store): \Illuminate\Cache\Repository ==> {
        invariant($store === 'test-locks', 'Use the configured lock store');
        return $cache;
    };
    $sessions = new StartSession($manager, $resolve);
    $middleware = (Request $r, Handler $next) ==> $sessions->handle($r, $next);
    $count = async (Request $request): Awaitable<Response> ==> {
        $session = $request->session as nonnull;
        $current = $session->get('count', 0) as int;
        await \HH\Asio\usleep(15000);
        $session->put('count', $current + 1);
        return new Response((string)($current + 1), 200);
    };
    $router = new Router();
    $router->get('/count', $count)->middleware($middleware)->block();
    $router->get('/immediate', $count)->middleware($middleware)->block(5, 0);
    $unblocked = $router->get('/unblocked', $count)
        ->middleware($middleware)
        ->block(8, 1)
        ->withoutBlocking();
    invariant(
        $unblocked->locksFor() is null && $unblocked->waitsFor() is null,
        'Clearing a route block removes its explicit settings',
    );
    $router->get('/exception', async $_ ==> {
        throw new \DomainException('Fixture handler failed');
    })
        ->middleware($middleware)
        ->block(5, 0);

    $seed = await $router->dispatch(new Request('GET', '/count'));
    $cookies = session_request($seed)->cookies;
    $id = ($cookies[Store::COOKIE] ?? null) as nonnull;
    $request = (string $path) ==>
        new Request('GET', $path, '', dict[], $cookies);
    concurrent {
        $one = await $router->dispatch($request('/count'));
        $two = await $router->dispatch($request('/count'));
    }
    invariant(
        $seed->body === '1' &&
            Vec\sort(vec[$one->body, $two->body]) === vec['2', '3'],
        'Blocked requests load and commit the same session in separate turns',
    );

    $key = 'session:'.(\hash('sha256', $id) as string);
    $held = $cache->lock($key, 20);
    invariant(await $held->acquire(), 'Session lock acquired');
    try {
        $blocked = $request('/immediate');
        try {
            await $router->dispatch($blocked);
            invariant_violation(
                'A zero-wait request acquired a held session lock',
            );
        } catch (LockTimeoutException $_) {
            invariant(
                $blocked->session is null,
                'Timeout precedes session handling',
            );
        }
        $different = await $router->dispatch(new Request('GET', '/immediate'));
        $allowed = await $router->dispatch($request('/unblocked'));
        invariant(
            $different->body === '1' && $allowed->body === '4',
            'Independent sessions and unblocked routes keep their own behavior',
        );

        $globalManager = (
            new \Illuminate\Session\SessionManager(
                new \Illuminate\Container\Container(),
                'fixture',
                null,
                shape(
                    'block' => true,
                    'block_store' => 'test-locks',
                    'block_lock_seconds' => 7,
                    'block_wait_seconds' => 0,
                ),
            )
        )->extend('fixture', $_ ==> $handler);
        $global = new StartSession($globalManager, $resolve);
        invariant(
            $globalManager->defaultRouteBlockLockSeconds() === 7,
            'The global duration is configured independently of route metadata',
        );
        try {
            await $global->handle($request('/'), $count);
            invariant_violation('Global blocking allowed a held session lock');
        } catch (LockTimeoutException $_) {
        }
    } finally {
        invariant(await $held->release(), 'Only the existing owner releases');
    }
    try {
        await $router->dispatch($request('/exception'));
        invariant_violation('The fixture handler was expected to fail');
    } catch (\DomainException $_) {
        $again = $cache->lock($key, 5);
        invariant(
            await $again->betweenBlockedAttemptsSleepFor(10)
                ->block(0, async () ==> true),
            'The middleware releases after failure',
        );
        invariant(
            await $again->get(async () ==> 'free') === 'free',
            'The lock is free again',
        );
    }
}

async function cookie_session_driver_contract(): Awaitable<void> {
    $clock = new Hacklar\Clock('UTC', 100);
    $previous = Str\repeat('p', 32);
    $former = new Encrypter($previous, 'aes-256-cbc');
    $current = (new Encrypter(Str\repeat('c', 32), 'aes-256-cbc'))
        ->previousKeys(vec[$previous]);
    $make = (Encrypter $crypt) ==> {
        $services = new \Illuminate\Container\Container();
        $services->instance<EncrypterContract>($crypt);
        $manager = new SessionManager(
            $services,
            'cookie',
            $clock,
            shape('encrypt' => true, 'lifetime' => 1),
        );
        $cookies = new EncryptCookies(
            $crypt,
            keyset[],
            CookieSessionHandler::isPayloadCookieName<>,
        );
        $sessions = new StartSession($manager);
        return (Request $request, Handler $next): Awaitable<Response> ==>
            $cookies->handle($request, $r ==> $sessions->handle($r, $next));
    };
    $old = $make($former);
    $handle = $make($current);
    $secret = "\x00\xffprivate value";
    $issue = async (Request $request): Awaitable<Response> ==> {
        $session = $request->session as nonnull;
        invariant(
            $session->handlerNeedsRequest(),
            'The cookie store binds to its request',
        );
        $session->put('secret', $secret);
        return new Response('', 200);
    };
    $read = async (Request $request): Awaitable<Response> ==> {
        $session = $request->session as nonnull;
        await \HH\Asio\later();
        return new Response($session->get('secret', 'empty') as string, 200);
    };
    $respond = (dict<string, string> $cookies) ==>
        new Request('GET', '/', '', dict[], $cookies);
    $seed = await $old($respond(dict[]), $issue);
    $issued = session_response_cookies($seed);
    $payloadName = (\HH\Lib\Vec\keys($issued)[1] ?? null) as nonnull;
    $sealed = ($issued[$payloadName] ?? null) as nonnull;
    $cookieStore = (new CookieSessionHandler($former, 1, false, $clock))
        ->forRequest($respond($issued));
    invariant(
        CookieSessionHandler::isPayloadCookieName($payloadName) &&
            $cookieStore->validateId(
                Str\strip_prefix($payloadName, CookieSessionHandler::PREFIX),
            ) &&
            !Str\contains($sealed, 'private') &&
            Str\contains($seed->additionalCookies[0], '; Secure; HttpOnly;'),
        'The payload is an authenticated second cookie with the same scope as the session ID',
    );

    $forged = $issued;
    $forged[$payloadName] =
        ($sealed[0] === 'A' ? 'B' : 'A').Str\slice($sealed, 1);
    concurrent {
        $restored = await $handle($respond($issued), $read);
        $rejected = await $handle($respond($forged), $read);
    }
    $updated = session_response_cookies($restored);
    invariant(
        $restored->body === $secret &&
            $rejected->body === 'empty' &&
            ($updated[$payloadName] ?? null) !== $sealed,
        'Concurrent requests isolate cookie state and read previous encryption keys',
    );

    $rotated = await $handle(
        $respond($updated),
        async $request ==> {
            await ($request->session as nonnull)->regenerate(true);
            return new Response('', 200);
        },
    );
    $rotatedCookies = session_response_cookies($rotated);
    invariant(
        ($rotatedCookies[$payloadName] ?? null) === '' &&
            Str\contains($rotated->additionalCookies[0], 'Max-Age=0'),
        'Regeneration expires the original payload cookie',
    );
    $nextName = (Vec\keys($rotatedCookies)[2] ?? null) as nonnull;
    $swapped = $rotatedCookies;
    $swapped[$nextName] = $sealed;
    $invalid = await $handle($respond($swapped), $read);
    invariant(
        $invalid->body === 'empty',
        'A payload cannot be moved to a different session ID',
    );

    $preview = new Request(
        'GET',
        '/',
        '',
        dict['Precognition' => 'true'],
        $rotatedCookies,
    );
    $previewResult = await $handle($preview, async $request ==> {
        $request->acceptPrecognition();
        ($request->session as nonnull)->put('secret', 'preview');
        return new Response('', 204);
    });
    invariant(
        $previewResult->additionalCookies === vec[],
        'Precognition emits no replacement payload',
    );
    $persisted = await $handle($respond($rotatedCookies), $read);
    invariant(
        $persisted->body === $secret,
        'The rotated payload keeps the previous attributes',
    );

    $response = new Response('', 200);
    try {
        await $handle(
            $respond(dict[]),
            async $request ==> {
                ($request->session as nonnull)->put(
                    'huge',
                    Str\repeat('x', 4096),
                );
                return $response;
            },
        );
        invariant_violation('An oversized session cookie was emitted');
    } catch (\LengthException $_) {
        invariant(
            ($response->headers['Set-Cookie'] ?? null) is null &&
                $response->additionalCookies === vec[],
            'An oversized payload leaves the response cookie set intact',
        );
    }

    $clock->advance(61);
    $expired = await $handle($respond($rotatedCookies), $read);
    invariant(
        $expired->body === 'empty',
        'The server enforces cookie payload expiration',
    );
}

async function session_middleware_controls(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $container = new \Illuminate\Container\Container();
    $disabled =
        new StartSession(new \Illuminate\Session\SessionManager($container));
    $plain = await $disabled->handle(
        new Request('GET', '/'),
        async $r ==> {
            invariant(
                $r->session is null,
                'No session is created without a configured driver',
            );
            return new Response('plain', 200);
        },
    );
    invariant(
        $plain->body === 'plain' &&
            ($plain->headers['Set-Cookie'] ?? null) is null,
        'Unconfigured session middleware passes the response through',
    );

    $store = new \Illuminate\Session\DatabaseSessionHandler($db);
    $expired = Str\repeat('e', 40);
    $current = Str\repeat('f', 40);
    await $store->write($current, '[]');
    await Hacklar\Writes::insert($db, 'lara_session_data', vec[dict[
        'id' => $expired,
        'payload' => \base64_encode('[]'),
        'last_activity' => \time() - 61,
    ]]);
    $query = Hacklar\Sql::raw('SELECT id FROM lara_session_data WHERE id = ')
        ->then(Hacklar\Sql::value($expired));
    $before = await $db->execute($query);
    invariant(
        ($before['rows'][0]['id'] ?? null) === $expired,
        'The expired fixture is still stored',
    );

    $manager = (
        new \Illuminate\Session\SessionManager(
            $container,
            'fixture',
            null,
            shape(
                'cookie' => 'tenant_session',
                'cookie_options' => shape(
                    'path' => '/account',
                    'domain' => 'example.test',
                    'http_only' => false,
                    'same_site' => 'none',
                    'partitioned' => true,
                ),
                'expire_on_close' => false,
                'lottery' => tuple(1, 1),
                'lifetime' => 1,
            ),
        )
    )->extend('fixture', $_ ==> $store);
    $middleware = new StartSession($manager);
    $response = await $middleware->handle(
        new Request('GET', '/account'),
        async $_ ==> new Response('', 200),
    );
    $cookie = $response->headers['Set-Cookie'] ?? '';
    invariant(
        Str\starts_with($cookie, 'tenant_session=') &&
            Str\contains(
                $cookie,
                '; Path=/account; Domain=example.test; Secure; SameSite=None',
            ) &&
            Str\contains($cookie, '; Max-Age=60; Expires=') &&
            Str\ends_with($cookie, '; Partitioned'),
        'Persistent session cookies use their configured scope and attributes',
    );
    $after = await $db->execute($query);
    $retained = await $store->read($current);
    invariant(
        $after['rows'] === vec[] && $retained === '[]',
        'A winning collection lottery awaits SQL cleanup and keeps active sessions',
    );

    $response = (new Response('', 200))->cookie(
        new \HackCompat\Http\Cookie(
            'plain',
            'value',
            0,
            '/',
            null,
            null,
            true,
            false,
            null,
        ),
    );
    invariant(
        ($response->headers['Set-Cookie'] ?? '') ===
            'plain=value; Path=/; Secure; HttpOnly',
        'An explicit null SameSite omits the attribute',
    );
}

async function cache_session_driver_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $cache = new \Illuminate\Cache\Repository(
        new \Illuminate\Cache\DatabaseStore($db, 'cache'),
    );
    $store = new \Illuminate\Session\CacheBasedSessionHandler($cache, 1);
    $data = "binary\x00data";
    await $store->write('fixture', $data);
    $valid = await $store->validateId('fixture');
    $stored = await $store->read('fixture');
    invariant(
        $valid && $stored === $data && $store->getCache() === $cache,
        'A cache store preserves binary session data',
    );
    await $store->destroy('fixture');
    $valid = await $store->validateId('fixture');
    $destroyed = await $store->read('fixture');
    invariant(
        !$valid && $destroyed === '',
        'Destroy removes the cached session',
    );
    await sessions_contract($store);
}

async function file_session_handler_contract(): Awaitable<void> {
    $root = \HH\Lib\OS\mkdtemp(\sys_get_temp_dir().'/larahack-session.XXXXXX');
    try {
        $now = 1000000;
        $clock = new Hacklar\Clock('UTC', $now);
        $services = new \Illuminate\Container\Container();
        $manager = new \Illuminate\Session\SessionManager(
            $services,
            'file',
            $clock,
            shape('files' => $root, 'lifetime' => 1),
        );
        $writer = $manager->driver() as \Illuminate\Session\FileSessionHandler;
        $reader = new \Illuminate\Session\FileSessionHandler(
            new \Illuminate\Filesystem\Filesystem(),
            $root,
            1,
            $clock,
        );
        invariant(
            \spl_object_hash($writer) === \spl_object_hash($manager->driver()),
            'The manager caches its configured file handler',
        );

        $data = "bytes\n\x00\xff";
        await $writer->write('session', $data);
        \touch($root.'/session', $now - 60);
        invariant(
            (await $reader->read('session')) === $data &&
                $reader->validateId('session'),
            'Separate handlers reopen binary data through the expiration second',
        );
        \touch($root.'/session', $now - 61);
        invariant(
            (await $reader->read('session')) === '' &&
                $reader->validateId('session'),
            'An expired file stays registered until it is collected',
        );
        await $writer->write('fresh', $data);
        \touch($root.'/fresh', $now);
        \file_put_contents($root.'/.hidden', 'keep');
        \touch($root.'/.hidden', $now - 600);
        $deleted = await $reader->gc(60);
        invariant(
            $deleted === 1 &&
                !$reader->validateId('session') &&
                $reader->validateId('fresh') &&
                \file_get_contents($root.'/.hidden') === 'keep',
            'Collection removes files older than the lifetime and skips dot files',
        );
        await $reader->destroy('fresh');
        invariant(
            !$writer->validateId('fresh'),
            'Destroy removes a shared entry',
        );
        await sessions_contract($writer);
        await session_flash_contract($reader);
    } finally {
        $files = \scandir($root);
        invariant($files is vec<_>, 'Expected session fixture directory');
        foreach ($files as $file) {
            if ($file !== '.' && $file !== '..')
                invariant(
                    \unlink($root.'/'.$file),
                    'Cannot remove session fixture file',
                );
        }
        invariant(\rmdir($root), 'Cannot remove session fixture directory');
    }
}

final class SessionMetadataUser {
    public function __construct(public int $id) {}
}

async function database_session_metadata(Connection $db): Awaitable<void> {
    await $db->execute(Sql::raw(
        'CREATE TEMPORARY TABLE session_metadata (id VARCHAR(255) PRIMARY KEY, user_id VARCHAR(255), ip_address VARCHAR(45), user_agent TEXT, payload TEXT NOT NULL, last_activity BIGINT NOT NULL)',
    ));
    $connections = new DatabaseManager();
    $connections->add('sessions', $db, null);
    $services = new Container();
    $services->instance<DatabaseManager>($connections);
    $clock = new Clock('UTC', 1000);
    $manager = new SessionManager($services, 'database', $clock, shape(
        'database_connection' => 'sessions',
        'database_table' => 'session_metadata',
        'database_metadata' => true,
        'database_user_id' => (Request $request) ==>
            $request->user<SessionMetadataUser>()?->id,
    ));
    $middleware = new StartSession($manager);
    $agent = Str\repeat('é', 504);
    $alice = new Request(
        'GET',
        '/',
        '',
        dict['User-Agent' => $agent],
        dict[],
        dict[],
        '2001:db8::7',
    );
    $guest =
        new Request('GET', '/', '', dict['X-Forwarded-For' => '198.51.100.8']);
    concurrent {
        await $middleware->handle($alice, async $request ==> {
            await \HH\Asio\usleep(1000);
            $request->setRequestUser('alice', new SessionMetadataUser(42));
            ($request->session as nonnull)->put('marker', 'kept');
            return new Response('ok', 200);
        });
        await $middleware->handle($guest, async $_ ==> new Response('ok', 200));
    }
    $aliceId = ($alice->session as nonnull)->id();
    $guestId = ($guest->session as nonnull)->id();
    $load = async (string $token) ==> {
        $result = await $db->execute(
            Sql::raw(
                'SELECT user_id, ip_address, user_agent, last_activity FROM session_metadata WHERE id = ',
            )
                ->then(Sql::value($token)),
        );
        return $result['rows'][0];
    };
    $aliceRow = await $load($aliceId);
    $guestRow = await $load($guestId);
    invariant(
        ($aliceRow['user_id'] ?? null) === '42' &&
            ($aliceRow['ip_address'] ?? null) === '2001:db8::7' &&
            ($aliceRow['user_agent'] ?? null) === Str\repeat('é', 500) &&
            (int)($aliceRow['last_activity'] ?? 0) === 1000,
        'A save records the typed user and request data with the last activity',
    );
    invariant(
        ($guestRow['user_id'] ?? null) is null &&
            ($guestRow['ip_address'] ?? null) is null &&
            ($guestRow['user_agent'] ?? null) === '',
        'Overlapping requests keep independent metadata and ignore raw forwarding headers',
    );

    $clock->advance(15);
    $update = new Request(
        'GET',
        '/',
        '',
        dict['user-agent' => "bad\xffagent"],
        dict[Store::COOKIE => $aliceId],
        dict[],
        '198.51.100.6',
    );
    await $middleware->handle($update, async $request ==> {
        invariant(
            $request->session?->get('marker') === 'kept',
            'The session payload keeps its existing format on the named connection',
        );
        return new Response('ok', 200);
    });
    $updated = await $load($aliceId);
    invariant(
        ($updated['user_id'] ?? null) is null &&
            ($updated['ip_address'] ?? null) === '198.51.100.6' &&
            \mb_check_encoding(
                ($updated['user_agent'] ?? '') as string,
                'UTF-8',
            ) &&
            (int)($updated['last_activity'] ?? 0) === 1015,
        'A new request replaces metadata and clears a previous user when anonymous',
    );
    $clock->advance(45);
    $handler = $manager->driver() as DatabaseSessionHandler;
    $collected = await $handler->gc(60);
    invariant(
        $collected === 1,
        'GC keeps its configured table and expiry semantics',
    );
}

function session_handler_lifecycle(): void {
    $array = new \Illuminate\Session\ArraySessionHandler(120);
    $null = new \Illuminate\Session\NullSessionHandler();
    $id = $array->create_sid();
    invariant(
        $array->open('/tmp', 'laravel_session') &&
            $array->close() &&
            $null->open('', '') &&
            $null->close() &&
            \Illuminate\Session\Store::acceptsCookieId($id) &&
            $id !== $null->create_sid(),
        'Session handlers open, close and mint ids',
    );
}

// The SessionGuard methods named after Laravel's AuthGuardTest cases:
// testForgetUserSetsUserToNull, testLogoutCurrentDeviceFiresLogoutEvent,
// the attempting listener, remember durations and logoutOtherDevices.
async function session_guard_parity_contract(Connection $db): Awaitable<void> {
    $guard = \Illuminate\Auth\SessionGuard::withProvider<SessionTestUser>(
        new Hacklar\BrowserAuth($db),
        new SessionTestUserProvider(),
        $user ==> $user->id,
        '/sign-in',
        'members',
    );
    $events = new \Illuminate\Events\Dispatcher<
        \Illuminate\Auth\SessionGuardEvent<SessionTestUser>,
    >();
    $guard->setDispatcher($events);
    $seen = new \HH\Lib\Ref(vec[]);
    $guard->attempting(async $event ==> {
        $seen->value[] = 'attempting:'.($event->credentials['id'] ?? '');
    });
    $events->listen(async $event ==> {
        if ($event is \Illuminate\Auth\Events\CurrentDeviceLogout<_>)
            $seen->value[] = 'current:'.$event->user->id;
        else if ($event is \Illuminate\Auth\Events\OtherDeviceLogout<_>)
            $seen->value[] = 'other:'.$event->user->id;
    });
    invariant(
        $guard->getName() ===
            'login_members_'.\sha1(nameof \Illuminate\Auth\SessionGuard) &&
            $guard->getRecallerName() === Hacklar\RememberLogin::COOKIE &&
            $guard->setRememberDuration(5) === $guard,
        'The guard names its session value, recaller cookie and remember duration',
    );

    $valid = dict['id' => 'guard-customer', 'password' => 'test-password'];
    $first = new Request('POST', '/sign-in');
    $missing = await $guard->getLastAttempted($first);
    $response = await $guard->attempt($first, $valid, true);
    $lastAttempted = await $guard->getLastAttempted($first);
    invariant(
        $missing is null &&
            $lastAttempted?->id === 'guard-customer' &&
            $guard->getUser($first)?->id === 'guard-customer' &&
            $seen->value === vec['attempting:guard-customer'],
        'Attempts record the last attempted user and run attempting listeners',
    );
    invariant(
        Str\contains($response?->headers['Set-Cookie'] ?? '', 'Max-Age=300') ||
            C\any(
                $response?->additionalCookies ?? vec[],
                $cookie ==>
                    Str\contains($cookie, Hacklar\RememberLogin::COOKIE) &&
                    Str\contains($cookie, 'Max-Age=300'),
            ),
        'The remember cookie lasts the configured duration',
    );
    $firstCookies = session_response_cookies($response as nonnull);
    $second = new Request('POST', '/sign-in');
    $secondResponse = await $guard->attempt($second, $valid);
    $secondCookies = session_response_cookies($secondResponse as nonnull);
    $csrf = dict['x-csrf-token' => $second->csrfToken as nonnull];

    $current = new Request('POST', '/', '', $csrf, $secondCookies);
    $rejected = null;
    try {
        await $guard->logoutOtherDevices($current, 'wrong');
    } catch (\InvalidArgumentException $error) {
        $rejected = $error->getMessage();
    }
    $user = await $guard->logoutOtherDevices($current, 'test-password');
    $otherGone =
        await $guard->guest(new Request('GET', '/', '', dict[], $firstCookies));
    $stillIn = await $guard->check(
        new Request('GET', '/', '', dict[], $secondCookies),
    );
    invariant(
        $rejected ===
            'The given password does not match the current password.' &&
            $user?->id === 'guard-customer' &&
            $otherGone &&
            $stillIn &&
            C\contains($seen->value, 'other:guard-customer'),
        'Logging out other devices keeps only the current session',
    );

    $guard->forgetUser($current);
    invariant(
        $guard->getUser($current) is null && !$guard->hasUser($current),
        'forgetUser clears the request user',
    );

    $device = new Request('POST', '/', '', $csrf, $secondCookies);
    await $guard->logoutCurrentDevice($device);
    $deviceGone = await $guard->guest(
        new Request('GET', '/', '', dict[], $secondCookies),
    );
    invariant(
        C\contains($seen->value, 'current:guard-customer') && $deviceGone,
        'Logging out the current device ends its session and fires the event',
    );
}

<<__EntryPoint>>
async function session_tests(): Awaitable<void> {
    session_handler_lifecycle();
    session_navigation_urls();
    await request_guard_contract();
    session_manager_selection();
    await in_memory_session_handlers();
    await session_serialization_and_lifecycle();
    await encrypted_session_middleware();
    await cookie_session_driver_contract();
    await file_session_handler_contract();
    $mysql = \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
    $connection = $mysql
        ? \App\connect()
        : \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:');
    $db = await $connection;
    try {
        if ($mysql) {
            await $db->execute(Hacklar\Sql::raw(
                'CREATE TEMPORARY TABLE lara_sessions (id CHAR(64) PRIMARY KEY, identity_hash CHAR(64) NOT NULL, principal TEXT NOT NULL, csrf CHAR(64) NOT NULL, expires BIGINT NOT NULL)',
            ));
            await $db->execute(Hacklar\Sql::raw(
                'CREATE TEMPORARY TABLE lara_remember (id CHAR(64) PRIMARY KEY, session_id CHAR(64) NOT NULL UNIQUE, salt CHAR(32) NOT NULL, identity_hash CHAR(64) NOT NULL, principal TEXT NOT NULL, expires BIGINT NOT NULL)',
            ));
            await $db->execute(Hacklar\Sql::raw(
                'CREATE TEMPORARY TABLE lara_session_data (id VARCHAR(255) PRIMARY KEY, user_id VARCHAR(255), ip_address VARCHAR(45), user_agent TEXT, payload TEXT NOT NULL, last_activity BIGINT NOT NULL)',
            ));
            await $db->execute(
                Hacklar\Sql::raw('CREATE TEMPORARY TABLE cache_locks (')
                    ->then(Hacklar\Sql::identifier('key'))
                    ->then(Hacklar\Sql::raw(
                        ' VARCHAR(255) NOT NULL PRIMARY KEY, owner VARCHAR(255) NOT NULL, expiration BIGINT NOT NULL)',
                    )),
            );
            await $db->execute(
                Hacklar\Sql::raw('CREATE TEMPORARY TABLE cache (')
                    ->then(Hacklar\Sql::identifier('key'))
                    ->then(Hacklar\Sql::raw(
                        ' VARCHAR(255) NOT NULL PRIMARY KEY, value MEDIUMTEXT NOT NULL, expiration BIGINT NOT NULL)',
                    )),
            );
        } else {
            await \Illuminate\Database\Migrations\Migrator::run(
                $db,
                \App\migrations(),
            );
            await typed_session_contract($db);
        }
        await stateful_guard_contract($db);
        await stateful_guard_transaction_contract($db);
        await auth_manager_contract($db);
        await auth_lifecycle_events_contract($db);
        await session_guard_parity_contract($db);
        await database_auth_provider_contract($db);
        await eloquent_auth_provider_contract($db);
        $store = new \Illuminate\Session\DatabaseSessionHandler($db);
        await sessions_contract($store);
        await session_data_contract($store);
        await session_flash_contract($store);
        await request_flash_contract($store);
        await session_navigation_contract($store);
        await navigation_redirect_contract($store);
        await csrf_contract($store);
        await session_manager_application($db);
        await session_blocking_contract(
            new \Illuminate\Cache\Repository(
                new \Illuminate\Cache\DatabaseStore($db, 'cache'),
            ),
            $store,
        );
        await session_middleware_controls($db);
        await cache_session_driver_contract($db);
        await database_session_metadata($db);
    } finally {
        await $db->close();
    }
}
