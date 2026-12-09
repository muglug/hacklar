namespace Hacklar\Test;

use namespace HH\Lib\C;
use type Illuminate\Auth\Access\{AuthorizationException, Gate, Response};
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Http\FormRequest;
use type Illuminate\Http\{Request, Response as HttpResponse};

final class TestAccessResponse extends Response {}

function access_response_metadata(): void {
    $allowed = TestAccessResponse::allow('You may publish', 'editor');
    invariant(
        /* HAKANA_IGNORE[StrictObjectEquality] Authorization returns this response instance. */
        $allowed->authorize() === $allowed &&
            $allowed->toArray() ===
                dict[
                    'allowed' => true,
                    'message' => 'You may publish',
                    'code' => 'editor',
                ] &&
            $allowed->__toString() === 'You may publish' &&
            Response::allow()->__toString() === '',
        'The response carries a decision, message and reason code',
    );

    $denied = Response::deny('Missing role', 'role_missing')->asNotFound();
    try {
        $denied->authorize();
        invariant_violation('A denied response must throw');
    } catch (AuthorizationException $error) {
        invariant(
            $error->response() === $denied &&
                $error->status() === 404 &&
                $error->getMessage() === 'Missing role' &&
                $error->getCode() === 0 &&
                $error->toResponse()->code() === 'role_missing' &&
                $error->toResponse()->status() === 404,
            'An exception carries the denial and can reconstruct its metadata',
        );
    }

    $previous = new \Exception('Underlying error');
    $error = new AuthorizationException(null, 17, $previous);
    invariant(
        $error->response() is null &&
            !$error->hasStatus() &&
            $error->getCode() === 17 &&
            $error->toResponse()->code() === 17 &&
            $error->getPrevious() === $previous,
        'A bare exception preserves its native integer code and exception chain',
    );
}

function typed_gate_responses(): void {
    $gate = (new Gate<int>(() ==> '12'))
        ->define('view', ($user, $id) ==> $user === (string)$id);
    invariant(
        $gate->allows('view', 12) &&
            $gate->authorize('view', 12)->allowed() &&
            $gate->forUser('13')->denies('view', 12) &&
            $gate->forUser('13')->raw('view', 12) === false &&
            $gate->forUser(null)->raw('view', 12) is null,
        'Gate abilities accept boolean decisions and skip guests',
    );
    try {
        $gate->forUser('13')->authorize('view', 12);
        invariant_violation('A false gate decision must throw');
    } catch (AuthorizationException $error) {
        invariant(
            $error->getMessage() === 'This action is unauthorized.',
            'Boolean denial throws the default denial',
        );
    }

    $denied = Response::denyAsNotFound('Document not found', 41);
    $gate = (new Gate<int>(() ==> 'suspended'))->define(
        'view',
        ($user, $id) ==> {
            if ($user === 'suspended')
                throw (new AuthorizationException('Suspended', 'suspension'))
                    ->withStatus(423);
            return $user === (string)$id ? Response::allow('Owner') : $denied;
        },
    );
    $suspended = $gate->inspect('view', 12);
    invariant(
        /* HAKANA_IGNORE[StrictObjectEquality] Inspection preserves the ability response. */
        $gate->forUser('13')->inspect('view', 12) === $denied &&
            $gate->forUser('12')->authorize('view', 12)->message() ===
                'Owner' &&
            $suspended->denied() &&
            $suspended->status() === 423 &&
            $suspended->code() === 'suspension',
        'Gate inspection returns typed decisions and normalizes exceptions',
    );
    try {
        $gate->forUser('13')->authorize('view', 12);
        invariant_violation('A typed gate denial must throw');
    } catch (AuthorizationException $error) {
        invariant(
            $error->response() === $denied &&
                $error->status() === 404 &&
                $error->getCode() === 41,
            'Gate authorization throws the typed decision with its metadata',
        );
    }
}

function gate_abilities(): void {
    $gate = new Gate<int>(() ==> '7');
    $gate->define('view', ($user, $id) ==> $user === (string)$id || $id === 0)
        ->define('edit', ($user, $id) ==> $user === (string)$id)
        ->define(
            'delete',
            ($_user, $_id) ==> {
                throw new AuthorizationException('Locked');
            },
        )
        ->before(($user, $_ability, $_id) ==> $user === 'admin' ? true : null)
        ->after(
            ($_user, $ability, $result, $_id) ==>
                $ability === 'archive' && $result is null ? true : null,
        )
        ->defaultDenialResponse(Response::denyWithStatus(418, 'Undefined'))
        ->define('noop', ($_user, $_id) ==> true);
    $admin = $gate->forUser('admin');
    invariant(
        $gate->has(vec['view', 'edit']) &&
            !$gate->has(vec['view', 'publish']) &&
            C\count($gate->abilities()) === 4 &&
            $gate->check(vec['view', 'edit'], 7) &&
            !$gate->check(vec['view', 'edit'], 0) &&
            $gate->any(vec['edit', 'view'], 0) &&
            $gate->none(vec['edit'], 8) &&
            $admin->check(vec['edit', 'delete', 'publish'], 8) &&
            $gate->check('archive', 8) &&
            $gate->inspect('delete', 7)->message() === 'Locked' &&
            $gate->inspect('publish', 7)->status() === 418,
        'Named abilities run before callbacks, then the ability, then after callbacks',
    );
    invariant(
        $gate->authorize('edit', 7)->allowed() &&
            $gate->allowIf(true)->allowed() &&
            $gate->allowIf($user ==> Response::allow($user))->message() ===
                '7' &&
            $gate->denyIf(false, 'Blocked', 'blocked')->allowed() &&
            $gate->denyWithStatus(409, 'Conflict', 'c')->status() === 409 &&
            $gate->denyAsNotFound('Missing', 'm')->status() === 404,
        'On-demand authorization and response helpers',
    );
    $thrown = 0;
    foreach (
        vec[
            () ==> $gate->allowIf(false, 'Nope', 'code'),
            () ==> $gate->denyIf(true),
            () ==> $gate->forUser(null)->allowIf($_user ==> true),
            () ==> $gate->authorize('edit', 8),
        ] as $attempt
    ) {
        try {
            $attempt();
        } catch (AuthorizationException $_) {
            $thrown++;
        }
    }
    invariant($thrown === 4, 'Denied on-demand checks throw');
}

final class AccessFormRequest extends FormRequest<string> {
    <<__Override>>
    public async function authorize(Request $request): Awaitable<Response> {
        await \HH\Asio\later();
        return ($request->form['allow'] ?? null) === 'yes'
            ? Response::allow()
            : Response::denyWithStatus(409, 'Edit is locked', 'locked');
    }

    <<__Override>>
    protected function failedAuthorization(Request $_request): noreturn {
        invariant_violation('A response denial carries its own exception');
    }

    <<__Override>>
    public function validate(Request $request): string {
        $request->form['validated'] = 'yes';
        return 'published';
    }
}

async function form_request_access_response(): Awaitable<void> {
    $app = Application::configure()
        ->withRouting(($router, $_services) ==> {
            $router->postForm(
                '/documents',
                new AccessFormRequest(),
                async ($_request, $data) ==> new HttpResponse($data, 201),
            );
        })
        ->create();
    $allowed = new Request('POST', '/documents');
    $allowed->form['allow'] = 'yes';
    $denied = new Request(
        'POST',
        '/documents',
        '',
        dict['Accept' => 'application/json'],
    );
    concurrent {
        $success = await $app->handle($allowed);
        $failure = await $app->handle($denied);
    }
    invariant(
        $success->status === 201 &&
            $success->body === 'published' &&
            ($allowed->form['validated'] ?? null) === 'yes' &&
            $failure->status === 409 &&
            $failure->body === '{"message":"Edit is locked"}' &&
            !\HH\Lib\C\contains_key($denied->form, 'validated'),
        'FormRequest allows typed responses and renders typed denials before validation',
    );
}

<<__EntryPoint>>
async function test_auth_access(): Awaitable<void> {
    access_response_metadata();
    typed_gate_responses();
    gate_abilities();
    await form_request_access_response();
    echo "Typed authorization responses passed\n";
}
