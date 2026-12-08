namespace Hacklar\Test;

use namespace HH\Lib\{C, Str};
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
use type Illuminate\Validation\{
    AfterValidationCallback,
    ValidationException,
    Validator,
};
use type Hacklar\{Cipher};
use type HackCompat\{Handler as MiddlewareNext};
use type Hacklar\Test\Support\FeatureTest;

final class ValidationResponseForm extends FormRequest<string> {
    protected ?string $redirect = '/validation/retry';
    protected ?string $errorBag = 'account';

    <<__Override>>
    protected function prepareForValidation(Request $request): void {
        if ($request->input('numeric_keys') === true) {
            $request->merge(dict[7 => 'integer key', 8 => 'omit-integer']);
        }
    }

    <<__Override>>
    public async function authorize(Request $request): Awaitable<bool> {
        return $request->input('deny') !== true;
    }

    <<__Override>>
    public function validate(Request $request): string {
        if ($request->input('response') === true) {
            throw new ValidationException(
                ValidationException::withMessages(dict[
                    'field' => 'Ignored by explicit response',
                ])->validator,
                new Response(
                    'Chosen response',
                    419,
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

type ControlledFormData = shape('name' => string);

final class ControlledValidationForm extends FormRequest<ControlledFormData> {
    protected bool $stopOnFirstFailure = true;

    public function __construct(private Ref<int> $hooks) {}

    <<__Override>>
    protected function prepareForValidation(Request $request): void {
        $supplied = $request->input('supplied');
        $request->merge(dict['normalized' => $supplied]);
        $request->context->set('form-stage', 'prepared');
    }

    <<__Override>>
    public async function authorize(Request $request): Awaitable<bool> {
        invariant(
            $request->context->get('form-stage') === 'prepared',
            'Preparation runs before authorization',
        );
        await \HH\RescheduleWaitHandle::create(
            \HH\RescheduleWaitHandle::QUEUE_DEFAULT,
            0,
        );
        $request->context->set('form-stage', 'authorized');
        return $request->input('denied') !== true;
    }

    <<__Override>>
    public function validationData(Request $request): dict<arraykey, mixed> {
        invariant(
            $request->context->get('form-stage') === 'authorized',
            'Authorization finishes before validation data is read',
        );
        $request->context->set('form-stage', 'selected');
        return $request->only('normalized', 'guarded', 'later');
    }

    <<__Override>>
    protected function withValidator(
        Request $request,
        Validator $validator,
    ): void {
        invariant(
            $request->context->get('form-stage') === 'selected',
            'The request data is available before configuring its validator',
        );
        $request->context->set('form-stage', 'configured');
        $this->hooks->value++;
        $validator->after($_checked ==> {
            invariant(
                $request->context->get('form-stage') === 'configured',
                'The registered callback runs once before the FormRequest callback',
            );
            $request->context->set('form-stage', 'hook-after');
        })
            ->field('guarded', vec[Validator::required()]);
    }

    <<__Override>>
    protected function after(
        Request $request,
        Validator $_validator,
    ): vec<AfterValidationCallback> {
        return vec[(Validator $checked) ==> {
            invariant(
                $request->context->get('form-stage') === 'hook-after',
                'The FormRequest callback follows withValidator callbacks',
            );
            $request->context->set('form-stage', 'after');
            if (($checked->getData()['normalized'] ?? null) === 'deny@ex.test')
                $checked->add('normalized', 'This address is unavailable.');
        }];
    }

    <<__Override>>
    public function validate(Request $request): ControlledFormData {
        $validator = $this->getValidatorInstance($request);
        $validator->field('normalized', vec[
            Validator::required(),
            Validator::text(16),
            Validator::email(),
        ]);
        $validator->field('later', vec[Validator::required()]);
        $validator->check();
        return shape('name' => $validator->safe()->string('normalized'));
    }

    <<__Override>>
    protected function passedValidation(Request $request): void {
        invariant(
            $request->context->get('form-stage') === 'after',
            'After callbacks finish before a successful form completes',
        );
        $request->context->set('form-stage', 'passed');
    }
}

async function routed_validation_controls(): Awaitable<void> {
    $hooks = new Ref(0);
    $client = await FeatureTest::create(
        vec[],
        $_ ==> Application::configure()->withRouting(($router, $_services) ==> {
            $router->postForm(
                '/control',
                new ControlledValidationForm($hooks),
                async (
                    Request $request,
                    ControlledFormData $data,
                ): Awaitable<Response> ==> {
                    return Response::json(dict[
                        'name' => $data['name'],
                        'stage' => $request->context->get('form-stage'),
                    ]);
                },
            );
        })
            ->create(),
    );
    try {
        concurrent {
            $invalid = await $client->json('POST', '/control', dict[
                'supplied' => 'longer than sixteen chars',
                'guarded' => true,
            ]);
            $valid = await $client->json('POST', '/control', dict[
                'supplied' => 'a@example.test',
                'name' => 'unvalidated override',
                'guarded' => true,
                'later' => 'present',
            ]);
            $denied =
                await $client->json('POST', '/control', dict['denied' => true]);
        }

        invariant(
            $invalid->status() === 422 &&
                (($invalid->json() as dict<_, _>)['errors'] ?? null) ===
                    dict[
                        'normalized' => vec[
                            'Enter text of at most 16 characters.',
                            'Enter a valid email address.',
                        ],
                    ] &&
                $valid->status() === 200 &&
                ($valid->json() as dict<_, _>) ===
                    dict['name' => 'a@example.test', 'stage' => 'passed'] &&
                $denied->status() === 403 &&
                $hooks->value === 2,
            'Concurrent routed requests isolate validators and only authorized requests configure them',
        );

        $hookFailure = await $client->json('POST', '/control', dict[]);
        invariant(
            $hookFailure->status() === 422 &&
                (($hookFailure->json() as dict<_, _>)['errors'] ?? null) ===
                    dict['guarded' => vec['This field is required.']] &&
                $hooks->value === 3,
            'Validation rules added by the hook use the configured stop behavior',
        );

        $afterFailure = await $client->json('POST', '/control', dict[
            'supplied' => 'deny@ex.test',
            'guarded' => true,
            'later' => 'present',
        ]);
        invariant(
            $afterFailure->status() === 422 &&
                (($afterFailure->json() as dict<_, _>)['errors'] ?? null) ===
                    dict['normalized' => vec['This address is unavailable.']] &&
                $hooks->value === 4,
            'A request-local callback failure reaches the normal validation response',
        );
    } finally {
        await $client->close();
    }
}

function validation_response_application(
    Encrypter $encrypter,
    Ref<int> $renders,
    bool $routeSession,
): Application {
    $session = new StartSession(new ArraySessionHandler(1));
    $cookies = new EncryptCookies($encrypter);
    $startSession = (Request $request, MiddlewareNext $next) ==>
        $session->handle($request, $next);
    $errors = (new Handler())->dontFlash('profile.secret')
        ->dontFlash(vec['one_time_code', 'rows.0.secret', 'numeric_keys', '8']);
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
                        return new Response('Form action reached', 201);
                    },
                );
            }
            $routes->get('/validation/retry', async $request ==> {
                $old = $request->old(null, dict[]);
                return Response::json(dict[
                    'errors' =>
                        $request->session?->get('errors', dict[]) ?? dict[],
                    'old' => $old,
                    'name' => $request->old('name', 'fallback'),
                    'numeric' => $request->old('7', 'fallback'),
                    'integer_key' => $old is dict<_, _> &&
                        C\contains_key($old, 7) &&
                        !C\contains_key($old, 8),
                ]);
            });
            $routes->addRoute(
                \Hacklar\Method::POST,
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
            $router->group(
                shape('middleware' => vec[$startSession]),
                $register,
            );
        else $register($router);
    })
        ->create();
}

async function validation_redirect_round_trip(
    FeatureTest $client,
    Encrypter $encrypter,
    Ref<int> $renders,
    dict<string, vec<string>> $expected,
): Awaitable<void> {
    $before = $renders->value;
    $redirect = await $client->json(
        'POST',
        '/validation?priority=query&from_query=retained',
        dict[
            'name' => null,
            'priority' => 'body',
            'current_password' => 'omit-current',
            'password' => 'omit-password',
            'password_confirmation' => 'omit-confirmation',
            'profile' => dict['secret' => 'omit-nested', 'keep' => 'retained'],
            'profile.secret' => 'omit-literal',
            'one_time_code' => 'omit-code',
            'rows' => vec[dict['secret' => 'omit-row', 'keep' => 'retained']],
            'numeric_keys' => true,
            '07' => 'string key',
            '8' => 'omit-literal',
            '08' => 'retain-string',
        ],
        dict['Accept' => 'text/html'],
    );
    $cookie = Str\split(
        $redirect->baseResponse->headers['Set-Cookie'] ?? '',
        ';',
        2,
    )[0];
    $prefix = Store::COOKIE.'=';
    invariant(
        $redirect->status() === 302 &&
            ($redirect->baseResponse->headers['Location'] ?? null) ===
                '/validation/retry' &&
            Str\starts_with($cookie, $prefix) &&
            $redirect->baseResponse->additionalCookies === vec[] &&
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

    $retried = await $client->json('GET', '/validation/retry');
    $expired = await $client->json('GET', '/validation/retry');
    invariant(
        ($retried->json() as dict<_, _>) ===
            dict[
                'errors' => dict['account' => $expected],
                'old' => dict[
                    'name' => null,
                    'priority' => 'body',
                    'profile' => dict['keep' => 'retained'],
                    'rows' => vec[dict['keep' => 'retained']],
                    '07' => 'string key',
                    '08' => 'retain-string',
                    // json() decodes numeric keys to integers, as PHP does.
                    7 => 'integer key',
                    'from_query' => 'retained',
                ],
                'name' => null,
                'numeric' => 'integer key',
                'integer_key' => true,
            ] &&
            ($expired->json() as dict<_, _>) ===
                dict[
                    'errors' => dict[],
                    'old' => dict[],
                    'name' => 'fallback',
                    'numeric' => 'fallback',
                    'integer_key' => false,
                ],
        'Filtered old input and errors survive exactly one encrypted session round trip',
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
    $client = await FeatureTest::create(
        vec[],
        $_ ==> validation_response_application($encrypter, $renders, false),
    );

    try {
        $initial = await $client->json('GET', '/validation/retry');
        invariant(
            ($initial->baseResponse->headers['Set-Cookie'] ?? null)
                is nonnull &&
                (new Request('GET', '/'))->old('missing', 'fallback') ===
                    'fallback',
            'A request without a session returns its old-input fallback',
        );
        $json = await $client->json(
            'POST',
            '/validation',
            dict['name' => 'json input'],
        );
        invariant(
            $json->status() === 409 &&
                ($json->json() as dict<_, _>) ===
                    dict[
                        'message' => 'A name is required. (and 2 more errors)',
                        'errors' => $expected,
                    ] &&
                ($json->baseResponse->headers['Location'] ?? null) is null,
            'JSON validation preserves its payload and uses the custom status',
        );
        $html = dict['Accept' => 'text/html'];
        $api = await $client->json(
            'POST',
            '/api/validation',
            dict['name' => 'api input'],
            $html,
        );
        $denied = await $client->json(
            'POST',
            '/validation',
            dict['deny' => true, 'name' => 'denied input'],
            $html,
        );
        $response = await $client->json(
            'POST',
            '/validation',
            dict['response' => true, 'name' => 'explicit response input'],
            $html,
        );
        invariant(
            $api->status() === 409 &&
                ($api->baseResponse->headers['Location'] ?? null) is null &&
                $denied->status() === 403 &&
                ($denied->baseResponse->headers['Location'] ?? null) is null &&
                $response->status() === 419 &&
                $response->getContent() === 'Chosen response' &&
                ($response->baseResponse->headers['X-Explicit'] ?? null) ===
                    'yes',
            'API negotiation, authorization and an explicit response precede redirect handling',
        );

        $unflashed = await $client->json('GET', '/validation/retry');
        invariant(
            (($unflashed->json() as dict<_, _>)['old'] ?? null) === dict[],
            'JSON failures, authorization failures, and supplied responses do not flash input',
        );

        await validation_redirect_round_trip(
            $client,
            $encrypter,
            $renders,
            $expected,
        );

        $overridden = await $client->json(
            'POST',
            '/validation',
            dict['_error_bag' => 'custom.bag'],
            $html,
        );
        $custom = await $client->json('GET', '/validation/retry');
        invariant(
            $overridden->status() === 302 &&
                (($custom->json() as dict<_, _>)['errors'] ?? null) ===
                    dict['custom.bag' => $expected],
            'A string error bag override is a literal bag name',
        );

        $inside =
            await $client->json('POST', '/validation/inside', dict[], $html);
        $insideErrors = await $client->json('GET', '/validation/retry');
        invariant(
            $inside->status() === 302 &&
                $inside->baseResponse->additionalCookies === vec[] &&
                (($insideErrors->json() as dict<_, _>)['errors'] ?? null) ===
                    dict['inside' => dict['nickname' => vec['Already taken.']]],
            'Rendering inside session middleware lets normal session persistence save once',
        );
    } finally {
        await $client->close();
    }
    $routeClient = await FeatureTest::create(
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
    await routed_validation_controls();
    echo
        "Validation exception rendering and encrypted session feedback passed\n";
}
