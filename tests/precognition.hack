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
use type Hacklar\Testing\Client;

type PrecognitionInput = shape('name' => string, 'confirmation' => string);

final class PreviewSubject {
    public function __construct(public bool $writable) {}
}

final class PreviewForm extends FormRequest<PrecognitionInput> {
    public function __construct(private Ref<vec<string>> $stages) {}

    <<__Override>>
    protected function prepareForValidation(Request $request): void {
        $this->stages->value[] = 'prepare';
        $request->merge(dict['name' => $request->inputValue('nickname')]);
        if ($request->isPrecognitive())
            $request->session?->put('preview-write', true);
    }

    <<__Override>>
    public async function authorize(Request $request): Awaitable<bool> {
        $this->stages->value[] = 'authorize';
        $subject = $request->route()?->parameter('subject');
        return $request->inputValue('denied') !== true &&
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
            if ($request->inputValue('reject_after') === true)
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
    $sessions = new StartSession(new ArraySessionHandler(), 60);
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
            $router->get('/raw', async $_request ==> new Response(200, 'raw'));
            $router->get(
                '/previewable',
                async $_request ==> new Response(200, 'normal'),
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
                async $_request ==> new Response(500, 'action'),
            )
                ->middleware(vec[
                    $supported,
                    async (Request $_request, Handler $_next) ==>
                        new Response(204, ''),
                ]);
        })
        ->create();
}

<<__EntryPoint>>
async function precognition_tests(): Awaitable<void> {
    $stages = new Ref<vec<string>>(vec[]);
    $client =
        await Client::create(vec[], $_db ==> preview_application($stages));
    try {
        $preview = dict['Precognition' => 'true'];
        $formData = dict['nickname' => 'Ada', 'confirmation' => 'yes'];
        $normal = await $client->request('POST', '/form', $formData);
        invariant(
            $normal->status === 201 &&
                ($normal->headers['vary'] ?? null) ===
                    'Accept-Language, Precognition' &&
                ($normal->headers['Precognition'] ?? null) is null &&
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
        $partial = await $client->request(
            'POST',
            '/form',
            dict['nickname' => 'Ada'],
            dict[
                'Precognition' => 'true',
                'Precognition-Validate-Only' => 'name',
            ],
        );
        invariant(
            $partial->status === 204 &&
                $partial->body === '' &&
                ($partial->headers['Precognition'] ?? null) === 'true' &&
                ($partial->headers['Precognition-Success'] ?? null) ===
                    'true' &&
                ($partial->headers['vary'] ?? null) ===
                    'Accept-Language, Precognition' &&
                $stages->value ===
                    vec['prepare', 'authorize', 'configure', 'after'],
            'A partial preview completes before required typed output and preserves the Vary response',
        );
        $session = await $client->request('GET', '/session');
        invariant(
            Client::jsonObject($session) === dict['preview_write' => false],
            'Accepted previews leave the persisted session unchanged',
        );

        $stages->value = vec[];
        $full = await $client->request('POST', '/form', $formData, $preview);
        invariant(
            $full->status === 204 &&
                ($full->headers['Precognition-Success'] ?? null) === 'true' &&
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

        $auth = await $client->request(
            'POST',
            '/form',
            dict['denied' => true],
            dict['Precognition' => 'true', 'Precognition-Validate-Only' => ''],
        );
        invariant(
            $auth->status === 403 &&
                ($auth->headers['Precognition'] ?? null) === 'true' &&
                ($auth->headers['Vary'] ?? null) === 'Precognition' &&
                ($auth->headers['Precognition-Success'] ?? null) is null,
            'Authorization still controls preview responses',
        );
        $forbidden =
            await $client->request('POST', '/form/locked', $formData, $preview);
        $bound = await $client->request(
            'POST',
            '/form/writable',
            $formData,
            $preview,
        );
        $missing = await $client->request(
            'POST',
            '/form/missing',
            $formData,
            $preview,
        );
        invariant(
            $forbidden->status === 403 &&
                $bound->status === 204 &&
                ($bound->headers['Precognition-Success'] ?? null) === 'true' &&
                $missing->status === 404 &&
                ($missing->headers['Precognition'] ?? null) === 'true',
            'A preview resolves route bindings before authorizing the form',
        );

        $after = await $client->request(
            'POST',
            '/form',
            dict['reject_after' => true],
            dict['Precognition' => 'true', 'Precognition-Validate-Only' => ''],
        );
        invariant(
            $after->status === 422 &&
                (Client::jsonObject($after)['errors'] ?? null) ===
                    dict['preview' => vec['Post-validation rejection.']] &&
                ($after->headers['Precognition'] ?? null) === 'true',
            'An empty filter still runs and reports post-validation hooks',
        );

        $raw = await $client->request('GET', '/raw', dict[], $preview);
        $get = await $client->request('GET', '/previewable', dict[], $preview);
        invariant(
            $raw->status === 200 &&
                $raw->body === 'raw' &&
                ($raw->headers['Precognition'] ?? null) is null &&
                $get->status === 204 &&
                ($get->headers['Precognition-Success'] ?? null) === 'true',
            'Only opted-in routes skip their actions on a preview',
        );

        $early =
            await $client->request('GET', '/short-circuit', dict[], $preview);
        invariant(
            $early->status === 204 &&
                ($early->headers['Precognition'] ?? null) === 'true' &&
                ($early->headers['Precognition-Success'] ?? null) is null,
            'A middleware short circuit carries the protocol header without signaling validation success',
        );

        await check_preview_fields($client);
    } finally {
        await $client->db->close();
    }
    echo "Precognitive request lifecycle passed\n";
}

async function check_preview_fields(Client $client): Awaitable<void> {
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
        $response = await $client->request('POST', '/form', $input, dict[
            'Precognition' => 'true',
            'Precognition-Validate-Only' => $filter,
        ]);
        invariant(
            $response->status === 422 &&
                (Client::jsonObject($response)['errors'] ?? null) === $errors &&
                ($response->headers['Precognition'] ?? null) === 'true' &&
                ($response->headers['Precognition-Success'] ?? null) is null,
            'A preview filters concrete indices and preserves escaped dots and literal spaces',
        );
    }

    $shallow = await $client->request('POST', '/form', $input, dict[
        'Precognition' => 'true',
        'Precognition-Validate-Only' => 'users.*',
    ]);
    $empty = await $client->request('POST', '/form', $input, dict[
        'Precognition' => 'true',
        'Precognition-Validate-Only' => '',
    ]);
    $notAccepted = await $client->request('POST', '/form', $input, dict[
        'Precognition-Validate-Only' => '',
    ]);
    invariant(
        $shallow->status === 204 &&
            $empty->status === 204 &&
            $notAccepted->status === 422 &&
            ($notAccepted->headers['Precognition'] ?? null) is null,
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
