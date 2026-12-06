namespace Hacklar\Test;

use type Illuminate\Auth\TokenGuard;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};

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
            $request->input() === dict['received' => true] &&
            $request->prefers(vec['text/html', 'application/json']) ===
                'application/json',
        'Request input and content negotiation consult the header names',
    );

    $request->headers['Content-Type'] =
        'application/x-www-form-urlencoded; charset=UTF-8';
    $request->cookies['Session'] = 'updated';
    invariant(
        $request->isForm() &&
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
}

<<__EntryPoint>>
async function test_request_headers(): Awaitable<void> {
    request_headers_and_cookies();
    request_content_negotiation();
    request_bearer_tokens();
    await token_guard_header_lookup();
    echo "Request header and cookie lookup passed\n";
}
