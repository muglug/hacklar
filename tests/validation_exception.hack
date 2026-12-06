namespace Lara\Test;

use namespace HH\Lib\Str;
use type HH\Lib\Ref;
use type Illuminate\Cookie\CookieValuePrefix;
use type Illuminate\Cookie\Middleware\EncryptCookies;
use type Illuminate\Encryption\Encrypter;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Exceptions\Handler;
use type Illuminate\Foundation\Http\FormRequest;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Router;
use type Illuminate\Session\{ArraySessionHandler, Store};
use type Illuminate\Session\Middleware\StartSession;
use type Illuminate\Validation\ValidationException;
use type Lara\{Cipher, Handler as MiddlewareNext};
use type Lara\Testing\Client;

final class ValidationResponseForm extends FormRequest<string> {
    protected ?string $redirect = '/validation/retry';
    protected ?string $errorBag = 'account';

    <<__Override>>
    public async function authorize(Request $request): Awaitable<bool> {
        return $request->inputValue('deny') !== true;
    }

    <<__Override>>
    public function validate(Request $request): string {
        if ($request->inputValue('response') === true) {
            throw new ValidationException(
                dict['field' => vec['Ignored by explicit response']],
                new Response(
                    419,
                    'Chosen response',
                    dict['X-Explicit' => 'yes'],
                ),
            );
        }

        throw ValidationException::withMessages(dict[
            'name' => 'A name is required.',
            'email' =>
                vec['Enter an email.', 'Enter an email.', 'Check the domain.'],
            'unused' => vec[],
        ])->status(409);
    }
}

function validation_response_application(
    Encrypter $encrypter,
    Ref<int> $renders,
    bool $routeSession,
): Application {
    $session = new StartSession(new ArraySessionHandler(), 60);
    $cookies = new EncryptCookies($encrypter);
    $startSession = (Request $request, MiddlewareNext $next) ==>
        $session->handle($request, $next);
    $errors = new Handler();
    $errors->renderUsing((Request $_request, \Throwable $error): ?Response ==> {
        if ($error is ValidationException) $renders->value++;
        return null;
    });
    $builder = Application::configure(null, $errors)
        ->withMiddleware(
            ($request, $next) ==> $cookies->handle($request, $next),
        );
    if (!$routeSession) $builder = $builder->withMiddleware($startSession);

    return $builder->withRouting(($router, $_services) ==> {
        $register = (Router $routes): void ==> {
            foreach (vec['/validation', '/api/validation'] as $path) {
                $routes->postForm(
                    $path,
                    new ValidationResponseForm(),
                    async (
                        Request $_request,
                        string $_input,
                    ): Awaitable<Response> ==> {
                        return new Response(201, 'Form action reached');
                    },
                );
            }
            $routes->get('/validation/retry', async $request ==> {
                return Response::json(
                    $request->session?->get('errors', dict[]) ?? dict[],
                );
            });
            $routes->addRoute(
                \Lara\Method::POST,
                '/validation/inside',
                async (Request $request): Awaitable<Response> ==> {
                    $error = ValidationException::withMessages(dict[
                        'nickname' => 'Already taken.',
                    ])->errorBag('inside')
                        ->redirectTo('/validation/retry');
                    return await (new Handler())->handleAsync($request, $error);
                },
            );
        };
        if ($routeSession)
            $router->group('', '', vec[$startSession], $register);
        else $register($router);
    })
        ->create();
}

async function validation_redirect_round_trip(
    Client $client,
    Encrypter $encrypter,
    Ref<int> $renders,
    dict<string, vec<string>> $expected,
): Awaitable<void> {
    $before = $renders->value;
    $redirect = await $client->request(
        'POST',
        '/validation',
        dict[],
        dict['Accept' => 'text/html'],
    );
    $cookie = Str\split($redirect->headers['Set-Cookie'] ?? '', ';', 2)[0];
    $prefix = Store::COOKIE.'=';
    invariant(
        $redirect->status === 302 &&
            ($redirect->headers['Location'] ?? null) === '/validation/retry' &&
            Str\starts_with($cookie, $prefix) &&
            $redirect->additionalCookies === vec[] &&
            $renders->value === $before + 1,
        'A configured browser failure is rendered once and sends one cookie',
    );
    $encrypted = Str\strip_prefix($cookie, $prefix);
    $value = $encrypter->decrypt(\rawurldecode($encrypted), false) as string;
    invariant(
        CookieValuePrefix::validate(
            Store::COOKIE,
            $value,
            $encrypter->getAllKeys(),
        ) is nonnull,
        'EncryptCookies protects the validation response session cookie',
    );

    $retried = await $client->request('GET', '/validation/retry');
    $expired = await $client->request('GET', '/validation/retry');
    invariant(
        Client::jsonObject($retried) === dict['account' => $expected] &&
            Client::jsonObject($expired) === dict[],
        'The named error bag survives exactly one encrypted session round trip',
    );
}

<<__EntryPoint>>
async function validation_exception_tests(): Awaitable<void> {
    $encrypter =
        new Encrypter('0123456789abcdef0123456789abcdef', Cipher::AES256CBC);
    $renders = new Ref(0);
    $expected = dict[
        'name' => vec['A name is required.'],
        'email' => vec['Enter an email.', 'Check the domain.'],
    ];
    $client = await Client::create(
        vec[],
        $_ ==> validation_response_application($encrypter, $renders, false),
    );

    try {
        $json = await $client->request('POST', '/validation');
        invariant(
            $json->status === 409 &&
                Client::jsonObject($json) ===
                    dict[
                        'message' => 'The submitted data is invalid',
                        'errors' => $expected,
                    ] &&
                ($json->headers['Location'] ?? null) is null,
            'JSON validation preserves its payload and uses the custom status',
        );
        $html = dict['Accept' => 'text/html'];
        $api = await $client->request('POST', '/api/validation', dict[], $html);
        $denied = await $client->request(
            'POST',
            '/validation',
            dict['deny' => true],
            $html,
        );
        $response = await $client->request(
            'POST',
            '/validation',
            dict['response' => true],
            $html,
        );
        invariant(
            $api->status === 409 &&
                ($api->headers['Location'] ?? null) is null &&
                $denied->status === 403 &&
                ($denied->headers['Location'] ?? null) is null &&
                $response->status === 419 &&
                $response->body === 'Chosen response' &&
                ($response->headers['X-Explicit'] ?? null) === 'yes',
            'API negotiation, authorization and an explicit response precede redirect handling',
        );

        await validation_redirect_round_trip(
            $client,
            $encrypter,
            $renders,
            $expected,
        );

        $overridden = await $client->request(
            'POST',
            '/validation',
            dict['_error_bag' => 'custom.bag'],
            $html,
        );
        $custom = await $client->request('GET', '/validation/retry');
        invariant(
            $overridden->status === 302 &&
                Client::jsonObject($custom) === dict['custom.bag' => $expected],
            'A string error bag override is a literal bag name',
        );

        $inside =
            await $client->request('POST', '/validation/inside', dict[], $html);
        $insideErrors = await $client->request('GET', '/validation/retry');
        invariant(
            $inside->status === 302 &&
                $inside->additionalCookies === vec[] &&
                Client::jsonObject($insideErrors) ===
                    dict['inside' => dict['nickname' => vec['Already taken.']]],
            'Rendering inside session middleware lets normal session persistence save once',
        );
    } finally {
        await $client->db->close();
    }
    $routeClient = await Client::create(
        vec[],
        $_ ==> validation_response_application($encrypter, $renders, true),
    );
    try {
        await validation_redirect_round_trip(
            $routeClient,
            $encrypter,
            $renders,
            $expected,
        );
    } finally {
        await $routeClient->db->close();
    }
    echo
        "Validation exception rendering and encrypted session feedback passed\n";
}
