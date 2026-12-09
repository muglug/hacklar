namespace Hacklar\Test;

use type HH\Lib\Ref;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Http\FormRequest;
use type Illuminate\Foundation\Http\Middleware\HandlePrecognitiveRequests;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Session\ArraySessionHandler;
use type Illuminate\Session\Middleware\StartSession;
use type Illuminate\Validation\{AfterValidationCallback, Validator};
use type Hacklar\{RouteModelBinding};
use type HackCompat\{Handler};
use type Hacklar\Test\Support\FeatureTest;

type PrecognitionInput = shape('name' => string, 'confirmation' => string);

final class PreviewSubject {
    public function __construct(public bool $writable) {}
}

final class PreviewForm extends FormRequest<PrecognitionInput> {
    public function __construct(private Ref<vec<string>> $stages) {}

    <<__Override>>
    protected function prepareForValidation(Request $request): void {
        $this->stages->value[] = 'prepare';
        $request->merge(dict['name' => $request->input('nickname')]);
        if ($request->isPrecognitive())
            $request->session?->put('preview-write', true);
    }

    <<__Override>>
    public async function authorize(Request $request): Awaitable<bool> {
        $this->stages->value[] = 'authorize';
        $subject = $request->route()?->parameter('subject');
        return $request->input('denied') !== true &&
            (
                $subject is null ||
                ($subject is PreviewSubject && $subject->writable)
            );
    }

    <<__Override>>
    protected function withValidator(
        Request $_request,
        Validator $_validator,
    ): void {
        $this->stages->value[] = 'configure';
    }

    <<__Override>>
    protected function after(
        Request $request,
        Validator $_validator,
    ): vec<AfterValidationCallback> {
        return vec[(Validator $validator) ==> {
            $this->stages->value[] = 'after';
            if ($request->input('reject_after') === true)
                $validator->add('preview', 'Post-validation rejection.');
        }];
    }

    <<__Override>>
    public function validate(Request $request): PrecognitionInput {
        $validator = $this->getValidatorInstance($request);
        $validator->field('name', vec[
            Validator::required(),
            Validator::text(30),
        ]);
        $validator->field('confirmation', vec[Validator::required()]);
        $validator->field('users.*.email', vec[
            Validator::required(),
            Validator::email(),
        ]);
        $validator->field('literal\\.dot', vec[Validator::email()]);
        $validator->field(' spaced ', vec[Validator::email()]);
        $data = $validator->validated();
        $this->stages->value[] = 'project';
        return shape(
            'name' => ($data['name'] ?? null) as string,
            'confirmation' => ($data['confirmation'] ?? null) as string,
        );
    }

    <<__Override>>
    protected function passedValidation(Request $_request): void {
        $this->stages->value[] = 'passed';
    }
}

function preview_application(Ref<vec<string>> $stages): Application {
    $preview = new HandlePrecognitiveRequests();
    $sessions = new StartSession(new ArraySessionHandler(1));
    return Application::configure()->withMiddleware(
        ($request, $next) ==> $sessions->handle($request, $next),
    )
        ->withRouting(($router, $_services) ==> {
            $supported = (Request $request, Handler $next) ==>
                $preview->handle($request, $next);
            $existingVary = async (
                Request $request,
                Handler $next,
            ): Awaitable<Response> ==> {
                $response = await $next($request);
                return $response->header('vary', 'Accept-Language');
            };
            $router->postForm(
                '/form/{subject?}',
                new PreviewForm($stages),
                async (
                    Request $_request,
                    PrecognitionInput $input,
                ): Awaitable<Response> ==> {
                    $stages->value[] = 'action';
                    return Response::json($input, 201);
                },
            )
                ->middleware(vec[$supported, $existingVary])
                ->bindModels(dict[
                    'subject' => RouteModelBinding::forModel<PreviewSubject>(
                        async ($value, $_field) ==> $value === 'missing'
                            ? null
                            : new PreviewSubject($value === 'writable'),
                    ),
                ]);
            $router->get('/raw', async $_request ==> new Response('raw', 200));
            $router->get(
                '/previewable',
                async $_request ==> new Response('normal', 200),
            )
                ->middleware($supported);
            $router->get(
                '/session',
                async $request ==> Response::json(dict[
                    'preview_write' =>
                        $request->session?->get('preview-write', false),
                ]),
            );
            $router->get(
                '/short-circuit',
                async $_request ==> new Response('action', 500),
            )
                ->middleware(vec[
                    $supported,
                    async (Request $_request, Handler $_next) ==>
                        new Response('', 204),
                ]);
        })
        ->create();
}

<<__EntryPoint>>
async function precognition_tests(): Awaitable<void> {
    $stages = new Ref<vec<string>>(vec[]);
    $client =
        await FeatureTest::create(vec[], $_db ==> preview_application($stages));
    try {
        $preview = dict['Precognition' => 'true'];
        $formData = dict['nickname' => 'Ada', 'confirmation' => 'yes'];
        $normal = await $client->json('POST', '/form', $formData);
        invariant(
            $normal->status() === 201 &&
                ($normal->baseResponse->headers['vary'] ?? null) ===
                    'Accept-Language, Precognition' &&
                ($normal->baseResponse->headers['Precognition'] ?? null)
                    is null &&
                $stages->value ===
                    vec[
                        'prepare',
                        'authorize',
                        'configure',
                        'after',
                        'project',
                        'passed',
                        'action',
                    ],
            'Opt-in responses vary while regular submissions retain their typed actions',
        );

        $stages->value = vec[];
        $partial = await $client->json(
            'POST',
            '/form',
            dict['nickname' => 'Ada'],
            dict[
                'Precognition' => 'true',
                'Precognition-Validate-Only' => 'name',
            ],
        );
        invariant(
            $partial->status() === 204 &&
                $partial->getContent() === '' &&
                ($partial->baseResponse->headers['Precognition'] ?? null) ===
                    'true' &&
                (
                    $partial->baseResponse->headers['Precognition-Success'] ??
                    null
                ) ===
                    'true' &&
                ($partial->baseResponse->headers['vary'] ?? null) ===
                    'Accept-Language, Precognition' &&
                $stages->value ===
                    vec['prepare', 'authorize', 'configure', 'after'],
            'A partial preview completes before required typed output and preserves the Vary response',
        );
        $session = await $client->json('GET', '/session');
        invariant(
            ($session->json() as dict<_, _>) === dict['preview_write' => false],
            'Accepted previews leave the persisted session unchanged',
        );

        $stages->value = vec[];
        $full = await $client->json('POST', '/form', $formData, $preview);
        invariant(
            $full->status() === 204 &&
                (
                    $full->baseResponse->headers['Precognition-Success'] ?? null
                ) ===
                    'true' &&
                $stages->value ===
                    vec[
                        'prepare',
                        'authorize',
                        'configure',
                        'after',
                        'project',
                        'passed',
                    ],
            'A full preview prepares and validates the form without calling the action',
        );

        $auth = await $client->json(
            'POST',
            '/form',
            dict['denied' => true],
            dict['Precognition' => 'true', 'Precognition-Validate-Only' => ''],
        );
        invariant(
            $auth->status() === 403 &&
                ($auth->baseResponse->headers['Precognition'] ?? null) ===
                    'true' &&
                \HH\Lib\Str\contains(
                    $auth->baseResponse->headers['Vary'] ?? '',
                    'Precognition',
                ) &&
                ($auth->baseResponse->headers['Precognition-Success'] ?? null)
                    is null,
            'Authorization still controls preview responses',
        );
        $forbidden =
            await $client->json('POST', '/form/locked', $formData, $preview);
        $bound =
            await $client->json('POST', '/form/writable', $formData, $preview);
        $missing =
            await $client->json('POST', '/form/missing', $formData, $preview);
        invariant(
            $forbidden->status() === 403 &&
                $bound->status() === 204 &&
                (
                    $bound->baseResponse->headers['Precognition-Success'] ??
                    null
                ) ===
                    'true' &&
                $missing->status() === 404 &&
                ($missing->baseResponse->headers['Precognition'] ?? null) ===
                    'true',
            'A preview resolves route bindings before authorizing the form',
        );

        $after = await $client->json(
            'POST',
            '/form',
            dict['reject_after' => true],
            dict['Precognition' => 'true', 'Precognition-Validate-Only' => ''],
        );
        invariant(
            $after->status() === 422 &&
                (($after->json() as dict<_, _>)['errors'] ?? null) ===
                    dict['preview' => vec['Post-validation rejection.']] &&
                ($after->baseResponse->headers['Precognition'] ?? null) ===
                    'true',
            'An empty filter still runs and reports post-validation hooks',
        );

        $raw = await $client->json('GET', '/raw', dict[], $preview);
        $get = await $client->json('GET', '/previewable', dict[], $preview);
        invariant(
            $raw->status() === 200 &&
                $raw->getContent() === 'raw' &&
                ($raw->baseResponse->headers['Precognition'] ?? null) is null &&
                $get->status() === 204 &&
                (
                    $get->baseResponse->headers['Precognition-Success'] ?? null
                ) ===
                    'true',
            'Only opted-in routes skip their actions on a preview',
        );

        $early = await $client->json('GET', '/short-circuit', dict[], $preview);
        invariant(
            $early->status() === 204 &&
                ($early->baseResponse->headers['Precognition'] ?? null) ===
                    'true' &&
                ($early->baseResponse->headers['Precognition-Success'] ?? null)
                    is null,
            'A middleware short circuit carries the protocol header without signaling validation success',
        );

        await check_preview_fields($client);
    } finally {
        await $client->close();
    }
    echo "Precognitive request lifecycle passed\n";
}

async function check_preview_fields(FeatureTest $client): Awaitable<void> {
    $input = dict[
        'users' => vec[dict[], dict['email' => 'invalid']],
        'literal.dot' => 'invalid',
        ' spaced ' => 'invalid',
    ];
    foreach (
        dict[
            'users.*.email' => dict[
                'users.0.email' => vec['This field is required.'],
                'users.1.email' => vec['Enter a valid email address.'],
            ],
            'users.1.email' =>
                dict['users.1.email' => vec['Enter a valid email address.']],
            'literal\\.dot, spaced ' => dict[
                'literal.dot' => vec['Enter a valid email address.'],
                ' spaced ' => vec['Enter a valid email address.'],
            ],
        ] as $filter => $errors
    ) {
        $response = await $client->json('POST', '/form', $input, dict[
            'Precognition' => 'true',
            'Precognition-Validate-Only' => $filter,
        ]);
        invariant(
            $response->status() === 422 &&
                (($response->json() as dict<_, _>)['errors'] ?? null) ===
                    $errors &&
                ($response->baseResponse->headers['Precognition'] ?? null) ===
                    'true' &&
                (
                    $response->baseResponse->headers['Precognition-Success'] ??
                    null
                ) is null,
            'A preview filters concrete indices and preserves escaped dots and literal spaces',
        );
    }

    $shallow = await $client->json('POST', '/form', $input, dict[
        'Precognition' => 'true',
        'Precognition-Validate-Only' => 'users.*',
    ]);
    $empty = await $client->json('POST', '/form', $input, dict[
        'Precognition' => 'true',
        'Precognition-Validate-Only' => '',
    ]);
    $notAccepted = await $client->json('POST', '/form', $input, dict[
        'Precognition-Validate-Only' => '',
    ]);
    invariant(
        $shallow->status() === 204 &&
            $empty->status() === 204 &&
            $notAccepted->status() === 422 &&
            ($notAccepted->baseResponse->headers['Precognition'] ?? null)
                is null,
        'Wildcards match one segment and filter fields only on accepted requests',
    );

    $request = new Request('POST', '/', '', dict[
        'Precognition-Validate-Only' => 'users.*.email',
    ]);
    $filtered = $request->filterPrecognitiveRules(dict[
        'users.1.email' => Validator::email(),
        'users.1.email.other' => Validator::email(),
    ]);
    invariant(
        \HH\Lib\Vec\keys($filtered) === vec['users.1.email'],
        'The request filter accepts already expanded rule paths',
    );
}
