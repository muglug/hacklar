namespace Hacklar\Test;

use type Illuminate\Auth\TokenGuard;
use type Illuminate\Foundation\Application;
use namespace HH\Lib\Str;
use type Hacklar\Method;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Route;

function request_headers_and_cookies(): void {
    $request = new Request(
        'POST',
        '/',
        '{"received":true}',
        dict[
            'Content-Type' => 'application/json',
            'aCCept' => 'application/json',
            'X-Empty' => '',
        ],
        dict['Session' => 'stored', 'empty' => ''],
    );
    invariant(
        $request->header('cONteNT-tYPe') === 'application/json' &&
            $request->hasHeader('x-empty') &&
            $request->header('X-Empty', 'fallback') === '' &&
            !$request->hasHeader('Missing') &&
            $request->header('Missing', 'fallback') === 'fallback' &&
            $request->header('Missing') is null,
        'Headers use case-insensitive names, including present empty values',
    );
    invariant(
        $request->cookie('Session') === 'stored' &&
            !$request->hasCookie('session') &&
            $request->cookie('session', 'fallback') === 'fallback' &&
            $request->cookie('session') is null &&
            $request->hasCookie('empty') &&
            $request->cookie('empty', 'fallback') === '',
        'Cookie lookup keeps name case and uses the fallback only for absent values',
    );
    invariant(
        $request->isJson() &&
            $request->array() === dict['received' => true] &&
            $request->prefers(vec['text/html', 'application/json']) ===
                'application/json',
        'Request input and content negotiation consult the header names',
    );

    $request->headers['Content-Type'] =
        'application/x-www-form-urlencoded; charset=UTF-8';
    $request->cookies['Session'] = 'updated';
    invariant(
        $request->getContentTypeFormat() === 'form' &&
            !$request->isJson() &&
            $request->cookie('Session') === 'updated',
        'Lookups reflect updates to the public input bags',
    );
    $request->headers['content-type'] = 'multipart/form-data';
    invariant(
        $request->header('CONTENT-TYPE') === 'multipart/form-data',
        'An existing normalized header is read before differently cased copies',
    );
}

function request_content_negotiation(): void {
    $request = new Request('GET', '/');
    $types = vec['text/html', 'application/json'];
    invariant(
        $request->acceptsAnyContentType() &&
            $request->acceptsHtml() &&
            $request->acceptsJson() &&
            !$request->wantsJson() &&
            !$request->expectsJson() &&
            $request->prefers($types) === 'text/html' &&
            $request->prefers(vec[]) is null,
        'An open Accept header allows either type and prefers the first offer',
    );
    $request->headers['aCcEpT'] = '  ';
    $request->headers['x-ReQUEstEd-With'] = 'XMLHttpRequest';
    invariant(
        $request->ajax() && !$request->pjax() && $request->expectsJson(),
        'AJAX on an open Accept header expects JSON',
    );
    $request->headers['X-PjAx'] = 'false';
    invariant(
        $request->pjax() && !$request->expectsJson(),
        'PJAX suppresses AJAX inference when the header has a truthy value',
    );
    $request->headers['X-PjAx'] = '0';
    $request->headers['aCcEpT'] = '*';
    invariant(
        !$request->pjax() &&
            $request->expectsJson() &&
            $request->prefers($types) === 'text/html',
        'The bare wildcard opens negotiation and zero is a false PJAX value',
    );
    $request->headers['x-ReQUEstEd-With'] = 'xmlhttprequest';
    invariant(
        !$request->ajax() && !$request->expectsJson(),
        'Only the header name is case insensitive in AJAX detection',
    );
    $request->headers['x-ReQUEstEd-With'] = 'XMLHttpRequest';
    $request->headers['X-PjAx'] = '1';
    $request->headers['Content-TYPe'] =
        'Application/vnd.example+JSON; charset=UTF-8';
    $request->headers['aCcEpT'] =
        'Application/vnd.example+JSON, text/html;q=0.8';
    invariant(
        $request->isJson() &&
            $request->wantsJson() &&
            $request->expectsJson() &&
            !$request->acceptsJson() &&
            $request->acceptsHtml() &&
            !$request->acceptsAnyContentType() &&
            $request->accepts(
                vec['image/png', 'application/vnd.example+json'],
            ) &&
            $request->prefers($types) === 'application/json',
        'Explicit vendor JSON overrides the PJAX heuristic and prefers generic JSON',
    );
    $request->headers['aCcEpT'] = 'application/json';
    invariant(
        $request->accepts('application/vnd.example+json') &&
            $request->prefers('application/vnd.example+json') is null &&
            Request::matchesType(
                'application/json',
                'application/vnd.example+json',
            ) &&
            !Request::matchesType(
                'application/json',
                'text/vnd.example+json',
            ) &&
            !Request::matchesType(
                'application/json',
                'application/vnd.example-json',
            ),
        'Vendor suffix matching is directional and preserves the major media type',
    );
    $request->headers['aCcEpT'] =
        'text/html;note="a\";q=0, b";q="0.7", application/json;Q=0.7';
    invariant(
        !$request->wantsJson() &&
            $request->acceptsJson() &&
            $request->prefers(vec['application/json', 'text/html']) ===
                'text/html',
        'Quoted delimiters preserve the quality and ties use header order',
    );
    $request->headers['aCcEpT'] =
        'application/json;q=0, application/*;q=0.9, */*;q=0.2';
    invariant(
        !$request->wantsJson() &&
            !$request->acceptsJson() &&
            $request->acceptsHtml() &&
            $request->prefers($types) === 'text/html',
        'An exact refusal controls the representation even with broader ranges',
    );
    $request->headers['aCcEpT'] = 'application/json;q=0, */*;q=0';
    invariant(
        !$request->wantsJson() &&
            !$request->acceptsAnyContentType() &&
            !$request->accepts($types) &&
            $request->prefers($types) is null,
        'A header refusing every representation is distinct from an open one',
    );
}

function request_bearer_tokens(): void {
    $request = new Request('GET', '/');
    invariant($request->bearerToken() is null, 'No header gives no token');
    foreach (
        dict[
            'Basic token' => null,
            'Bearer' => null,
            "Bearer\ttoken" => null,
            'Bearer ' => '',
            'Bearer , more' => '',
            'bEaReR demo-token' => 'demo-token',
            'Basic token, Bearer earlier, prefix BEARER final   , other' =>
                'final   ',
            'Bearer  leading space, Basic lower' => ' leading space',
        ] as $header => $expected
    ) {
        $request->headers['aUtHoRiZaTiOn'] = $header;
        invariant(
            $request->bearerToken() === $expected,
            'Bearer extraction follows the final case-insensitive marker',
        );
    }
}

async function token_guard_header_lookup(): Awaitable<void> {
    $resolved = new \HH\Lib\Ref(vec[]);
    $guard = new TokenGuard(async $token ==> {
        $resolved->value[] = $token;
        return $token === 'example-token' ? 'example-user' : null;
    });
    $app = Application::configure()
        ->withMiddleware(($request, $next) ==> $guard->handle($request, $next))
        ->withRouting(($router, $_services) ==> {
            $router->get(
                '/api/who',
                async $request ==>
                    Response::json(dict['user' => $request->principal]),
            );
        })
        ->create();
    $reply = await $app->handle(
        new Request(
            'GET',
            '/api/who',
            '',
            dict['AuthorIZation' => 'bEaReR example-token'],
        ),
    );
    invariant(
        $reply->status === 200 && $reply->body === '{"user":"example-user"}',
        'The token guard reads authorization regardless of header name case',
    );
    foreach (
        vec[
            'Basic example-token, Bearer example-token',
            'Bearer example-token, other',
            'Bearer  example-token',
            "Bearer example-token\n",
        ] as $header
    ) {
        $request = new Request(
            'GET',
            '/api/who',
            '',
            dict['authorization' => $header],
        );
        invariant(
            $request->bearerToken() is nonnull,
            'The extractor sees a bearer marker',
        );
        $response = await $app->handle($request);
        invariant(
            $response->status === 401 &&
                ($response->headers['WWW-Authenticate'] ?? null) === 'Bearer',
            'The token guard rejects malformed credentials before resolution',
        );
    }
    invariant(
        $resolved->value === vec['example-token'],
        'Only the validated token was resolved',
    );
    $signed = new Request(
        'GET',
        '/',
        '',
        dict['Authorization' => 'Bearer example-token'],
    );
    $anonymous = new Request('GET', '/');
    $before = $guard->hasUser($signed);
    $id = await $guard->id($signed);
    $user = await $guard->user($signed);
    $userGuard = TokenGuard::forUser(
        async $token ==> $token === 'example-token' ? $signed : null,
        $_ ==> 'request-user',
    );
    $typed = new Request(
        'GET',
        '/',
        '',
        dict['Authorization' => 'Bearer example-token'],
    );
    $checked = await $guard->check($signed);
    $signedGuest = await $guard->guest($signed);
    $anonymousGuest = await $guard->guest($anonymous);
    $typedUser = await $userGuard->user($typed);
    invariant(
        !$before &&
            $id === 'example-user' &&
            $user is null &&
            $guard->hasUser($signed) &&
            $checked &&
            !$signedGuest &&
            $anonymousGuest &&
            !$guard->hasUser($anonymous) &&
            $guard->getTokenForRequest($signed) === 'example-token' &&
            $guard->getTokenForRequest($anonymous) is null &&
            $typedUser === $signed &&
            $typed->principal === 'request-user',
        'Token guards resolve and record the request principal',
    );
    $forgotten = $guard->setUser($anonymous, 'assigned', $signed)
        ->forgetUser($signed);
    invariant(
        !$forgotten->hasUser($signed) &&
            $anonymous->principal === 'assigned' &&
            $anonymous->user<Request>() === $signed &&
            $signed->principal is null,
        'Token guards set and forget users',
    );
}

function request_resolvers_and_locale(): void {
    $request = new Request('GET', '/');
    invariant(
        $request->user<Request>() is null &&
            $request->getUserResolver()() is null,
        'No user without a guard or resolver',
    );
    $resolved = new Request('GET', '/resolved');
    $request->setUserResolver(() ==> $resolved)->setRequestLocale('fr');
    invariant(
        $request->user<Request>() === $resolved &&
            $request->getUserResolver()() === $resolved &&
            $request->duplicate()->user<Request>() === $resolved &&
            $request->getLocale() === 'fr',
        'The user resolver supplies the user',
    );
    $plain = new Request('GET', '/');
    $plain->setDefaultRequestLocale('de');
    invariant($plain->getLocale() === 'de', 'The default locale applies');
}

function request_url_and_input_helpers(): void {
    $request = new Request(
        'get',
        '/posts/hello%20world/comments',
        '',
        dict[
            'host' => 'Example.COM:8443',
            'user-agent' => 'Agent/1.0',
            'accept' => 'text/markdown;q=0.4, application/json, text/plain;q=0',
        ],
        dict[],
        dict['page' => '2', 'sort' => 'new'],
        '203.0.113.9',
        dict['title' => 'Draft', 'meta' => dict['tag' => 'news']],
        'page=2&sort=new',
        'https',
    );
    $request->setRouteResolver(
        () ==> new Route(
            vec[Method::GET],
            '/posts/{post}/comments',
            async $_ ==> new Response('', 200),
            vec[],
            '',
            'posts.comments',
        ),
    );
    invariant(
        $request->method() === 'GET' &&
            $request->path() === 'posts/hello%20world/comments' &&
            $request->decodedPath() === 'posts/hello world/comments' &&
            $request->segments() === vec['posts', 'hello world', 'comments'] &&
            $request->segment(2) === 'hello world' &&
            $request->segment(9, 'none') === 'none' &&
            $request->is('posts/*', 'admin') &&
            !$request->is('admin/*') &&
            $request->routeIs('posts.*') &&
            !$request->routeIs('users.*') &&
            $request->fullUrlIs('https://example.com:8443/posts/*'),
        'Paths, segments and patterns follow the request target',
    );
    invariant(
        $request->host() === 'example.com' &&
            $request->httpHost() === 'example.com:8443' &&
            $request->root() === 'https://example.com:8443' &&
            $request->secure() &&
            $request->ip() === '203.0.113.9' &&
            $request->ips() === vec['203.0.113.9'] &&
            $request->userAgent() === 'Agent/1.0' &&
            $request->server('HTTP_USER_AGENT') === 'Agent/1.0' &&
            $request->server('REQUEST_URI') ===
                '/posts/hello%20world/comments?page=2&sort=new' &&
            $request->server('HTTPS') === 'on' &&
            $request->server('MISSING', 'fallback') === 'fallback',
        'Host and client details come from the headers and connection',
    );
    invariant(
        $request->fullUrlWithQuery(dict['page' => '3']) ===
            'https://example.com:8443/posts/hello%20world/comments?page=3&sort=new' &&
            $request->fullUrlWithoutQuery('page') ===
                'https://example.com:8443/posts/hello%20world/comments?sort=new' &&
            $request->fullUrlWithoutQuery(vec['page', 'sort']) ===
                'https://example.com:8443/posts/hello%20world/comments',
        'Query string helpers rebuild the full URL',
    );
    $bare = new Request('GET', '/', '', dict['host' => 'example.com']);
    invariant(
        $bare->path() === '/' &&
            $bare->segments() === vec[] &&
            $bare->ip() is null &&
            $bare->ips() === vec[] &&
            !$bare->secure() &&
            $bare->fullUrlWithQuery(dict['a' => '1']) ===
                'http://example.com/?a=1' &&
            $bare->format() === 'html' &&
            $bare->format('json') === 'json' &&
            !$bare->hasSession() &&
            ($bare->getRouteResolver())() is null,
        'A bare request uses defaults',
    );
    invariant(
        $request->getAcceptableContentTypes() ===
            vec['application/json', 'text/markdown'] &&
            $request->format() === 'json' &&
            !$request->wantsMarkdown() &&
            $request->acceptsMarkdown() &&
            (new Request('GET', '/', '', dict['accept' => 'text/markdown']))
                ->wantsMarkdown(),
        'Content types are ordered by quality',
    );
    invariant(
        Str\length($request->fingerprint()) === 40 &&
            $request->getRouteResolver()()?->getName() === 'posts.comments',
        'The fingerprint hashes the route and client',
    );

    $copy = Request::createFrom($request)->instance();
    $copy->offsetSet('page', '5');
    $copy->offsetUnset('sort');
    invariant(
        $copy !== $request &&
            $copy->offsetGet('page') === '5' &&
            $copy->offsetExists('page') &&
            !$copy->offsetExists('sort') &&
            idx($request->query, 'sort') === 'new' &&
            $copy->toArray() === dict['page' => '5'] &&
            $copy->get('title') === 'Draft' &&
            $copy->get('missing', 'none') === 'none' &&
            $copy->post('meta') === dict['tag' => 'news'] &&
            $copy->post('meta.tag') is null &&
            $copy->post() === $request->form &&
            $copy->fluent()->get('page') === '5' &&
            $request->duplicate(dict['q' => 'x'], dict[])->toArray() ===
                dict['q' => 'x'],
        'Duplicated requests own their input',
    );

    $seen = new \HH\Lib\Ref(vec[]);
    $copy
        ->whenHas('page', $value ==> {
            $seen->value[] = 'has:'.(string)$value;
        });
    $copy->whenHas('nope', $_ ==> {}, () ==> {
        $seen->value[] = 'has-default';
    });
    $copy->whenFilled('page', $value ==> {
        $seen->value[] = 'filled:'.(string)$value;
    });
    $copy->whenFilled('nope', $_ ==> {}, () ==> {
        $seen->value[] = 'filled-default';
    });
    $copy->whenMissing('nope', $_ ==> {
        $seen->value[] = 'missing';
    });
    $copy->whenMissing('page', $_ ==> {}, () ==> {
        $seen->value[] = 'missing-default';
    });
    invariant(
        $seen->value ===
            vec[
                'has:5',
                'has-default',
                'filled:5',
                'filled-default',
                'missing',
                'missing-default',
            ],
        'Conditional input callbacks run for the matching branch',
    );

    $json = new Request(
        'POST',
        '/',
        '{"a":1}',
        dict['content-type' => 'application/json'],
    );
    invariant(
        $json->setJson(dict['b' => 2])->array() === dict['b' => 2],
        'Replacing the JSON payload changes the input',
    );

    $session = new \Illuminate\Session\Store(
        'browser_session',
        new \Illuminate\Session\ArraySessionHandler(1),
    );
    $bare->setLaravelSession($session);
    invariant(
        $bare->hasSession() &&
            $bare->getSession() === $session &&
            $bare->session() === $session,
        'The session store can be attached to a request',
    );
}

<<__EntryPoint>>
async function test_request_headers(): Awaitable<void> {
    request_headers_and_cookies();
    request_content_negotiation();
    request_bearer_tokens();
    request_url_and_input_helpers();
    request_resolvers_and_locale();
    await token_guard_header_lookup();
    echo "Request header and cookie lookup passed\n";
}
