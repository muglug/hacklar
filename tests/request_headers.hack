namespace Lara\Test;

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
    request_bearer_tokens();
    await token_guard_header_lookup();
    echo "Request header and cookie lookup passed\n";
}
