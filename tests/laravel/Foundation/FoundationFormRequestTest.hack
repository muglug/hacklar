namespace Hacklar\Test\Laravel\Foundation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\Access\{
    AuthorizationDecision,
    AuthorizationException,
    Response as AccessResponse,
};
use type Illuminate\Foundation\Http\FormRequest;
use type Illuminate\Foundation\Http\Attributes\ErrorBag;
use type Illuminate\Http\Request;
use type Illuminate\Validation\{ValidationException, Validator};

/**
 * Port of laravel/framework tests/Foundation/FoundationFormRequestTest.php.
 *
 * Hack differences:
 * - A form request wraps the request it validates (see FormRequest), so
 *   createRequest() builds a Request and the form request validates it:
 *   validateResolved($request) and validated($request) take it, and
 *   validated() returns the typed result of validate(), whose rules are
 *   Validator::field() calls rather than a rules() dict.
 * - Inside the form request the request's methods are forwarded:
 *   $this->replace(), $this->all() and $this->input() read and write the
 *   wrapped request, as Laravel's inherited methods do.
 * - Authorization takes the request and is awaited.
 *
 * Left out:
 * - validated('key') and safe(): validated() is the typed value validate()
 *   returns, not a dict to read keys from.
 * - The FailOnUnknownFields tests: the attribute is not ported, as rules
 *   are code rather than a dict naming the known fields.
 * - The redirector and route attribute tests (testAttributesAreInherited*,
 *   testChild*Override*): they need Laravel's Redirector and URL generator
 *   mocks; the attributes are covered by tests/validation_exception.hack.
 * - testValidatedMethodNotValidateTwice: validated() validates the request
 *   it is given each time.
 * - testAfterMethod and testRequestWithGetRules: they rely on rules()
 *   and the container's method injection.
 */
final class FoundationFormRequestTest extends TestCase {
    private static function createRequest(
        dict<arraykey, mixed> $payload,
    ): Request {
        return Request::create('/', 'GET', $payload);
    }

    public async function testValidatedMethodReturnsTheValidatedData(
    ): Awaitable<void> {
        $request = self::createRequest(
            dict['name' => 'specified', 'with' => 'extras'],
        );

        self::assertEquals(
            dict['name' => 'specified'],
            await (new FoundationTestFormRequestStub())->validated($request),
        );
    }

    public async function testValidatedMethodReturnsTheValidatedDataNestedRules(
    ): Awaitable<void> {
        $payload = dict[
            'nested' => dict['foo' => 'bar', 'baz' => ''],
            'array' => vec[1, 2],
        ];
        $request = self::createRequest($payload);

        self::assertEquals(
            dict['nested' => dict['foo' => 'bar'], 'array' => vec[1, 2]],
            await (new FoundationTestFormRequestNestedStub())
                ->validated($request),
        );
    }

    public async function testValidateThrowsWhenValidationFails(
    ): Awaitable<void> {
        $request = self::createRequest(dict['no' => 'name']);

        await self::assertThrowsAsync(
            ValidationException::class,
            () ==> (new FoundationTestFormRequestStub())
                ->validateResolved($request),
        );
    }

    public async function testValidateThrowsWhenValidationFailsWithConfiguredErrorBagAttribute(
    ): Awaitable<void> {
        $request = self::createRequest(dict['no' => 'name']);

        try {
            await (new FoundationTestFormRequestWithErrorBagAttribute())
                ->validateResolved($request);
            self::fail('Expected a ValidationException.');
        } catch (ValidationException $exception) {
            self::assertSame('login', $exception->errorBag);
        }
    }

    public async function testValidateMethodThrowsWhenAuthorizationFails(
    ): Awaitable<void> {
        await self::assertThrowsAsync(
            AuthorizationException::class,
            () ==> (new FoundationTestFormRequestForbiddenStub())
                ->validateResolved(self::createRequest(dict[])),
            'This action is unauthorized.',
        );
    }

    public async function testValidateThrowsExceptionFromAuthorizationResponse(
    ): Awaitable<void> {
        await self::assertThrowsAsync(
            AuthorizationException::class,
            () ==> (new FoundationTestFormRequestForbiddenWithResponseStub())
                ->validateResolved(self::createRequest(dict[])),
            'foo',
        );
    }

    public async function testValidateDoesntThrowExceptionFromResponseAllowed(
    ): Awaitable<void> {
        $request = self::createRequest(dict[]);

        self::assertSame(
            dict[],
            await (new FoundationTestFormRequestPassesWithResponseStub())
                ->validated($request),
        );
    }

    public async function testPrepareForValidationRunsBeforeValidation(
    ): Awaitable<void> {
        $request = self::createRequest(dict[]);

        // 'name' is required; the only way validation can succeed against an
        // empty payload is if prepareForValidation() injected it beforehand.
        self::assertSame(
            dict['name' => 'Taylor'],
            await (new FoundationTestFormRequestHooks())->validated($request),
        );
    }

    public async function testAfterValidationRunsAfterValidation(
    ): Awaitable<void> {
        $request = self::createRequest(dict[]);
        $form = new FoundationTestFormRequestHooks();

        await $form->validateResolved($request);

        self::assertEquals(dict['name' => 'Adam'], $form->all());
        self::assertEquals(dict['name' => 'Adam'], $request->all());
    }

    // Not upstream: the request API is forwarded to the wrapped request.
    public function testRequestMethodsAreForwarded(): void {
        $request = Request::create(
            'https://example.com/users?page=2',
            'POST',
            dict['name' => ' Taylor ', 'admin' => '1'],
        );
        $form = FormRequest::createFrom(
            $request,
            new FoundationTestFormRequestStub(),
        );

        self::assertNotSame($request, $form->request());
        self::assertSame('POST', $form->method());
        self::assertTrue($form->isMethod('post'));
        self::assertSame('users', $form->path());
        self::assertSame('example.com', $form->getHost());
        self::assertSame(' Taylor ', $form->input('name'));
        self::assertSame(' Taylor ', $form->string('name'));
        self::assertTrue($form->boolean('admin'));
        self::assertTrue($form->has('name'));
        self::assertSame('2', $form->query('page'));
        self::assertSame($form, $form->merge(dict['role' => 'owner']));
        self::assertSame('owner', $form->request()->input('role'));
        self::assertSame(
            dict['name' => ' Taylor ', 'role' => 'owner'],
            $form->only(vec['name', 'role']),
        );
    }

    // Not upstream: messages() and attributes() reach the validator.
    public async function testCustomMessagesAndAttributes(): Awaitable<void> {
        try {
            await (new FoundationTestFormRequestMessagesStub())
                ->validateResolved(self::createRequest(dict[]));
            self::fail('Expected a ValidationException.');
        } catch (ValidationException $exception) {
            self::assertSame(
                'Your full name is needed.',
                $exception->validator->errors()->first('name'),
            );
        }
    }

    // Not upstream: setValidator() replaces the validator.
    public async function testSetValidator(): Awaitable<void> {
        $form = (new FoundationTestFormRequestStub())
            ->setValidator(new Validator(null, dict['name' => 'given']));

        self::assertEquals(
            dict['name' => 'given'],
            await $form->validated(self::createRequest(dict[])),
        );
    }

    // Not upstream: an unbound form request has no request.
    public function testUnboundFormRequestThrows(): void {
        self::assertThrows(
            \LogicException::class,
            () ==> (new FoundationTestFormRequestStub())->input('name'),
        );
    }
}

abstract class FoundationTestFormRequestBase
    extends FormRequest<dict<arraykey, mixed>> {
    <<__Override>>
    public function validate(Request $request): dict<arraykey, mixed> {
        $validator = $this->getValidatorInstance($request);
        $validator->field('name', vec[Validator::required()]);
        return $validator->validated();
    }
}

final class FoundationTestFormRequestNestedStub
    extends FormRequest<dict<arraykey, mixed>> {
    <<__Override>>
    public function validate(Request $request): dict<arraykey, mixed> {
        $validator = $this->getValidatorInstance($request);
        $validator->field('nested.foo', vec[Validator::required()]);
        $validator->field(
            'array.*',
            vec[Validator::number(\PHP_INT_MIN, \PHP_INT_MAX)],
        );
        return $validator->validated();
    }
}

final class FoundationTestFormRequestStub
    extends FoundationTestFormRequestBase {}

<<ErrorBag('login')>>
final class FoundationTestFormRequestWithErrorBagAttribute
    extends FoundationTestFormRequestBase {}

final class FoundationTestFormRequestForbiddenStub
    extends FoundationTestFormRequestBase {
    <<__Override>>
    public async function authorize(
        Request $_request,
    ): Awaitable<AuthorizationDecision> {
        return false;
    }
}

final class FoundationTestFormRequestForbiddenWithResponseStub
    extends FoundationTestFormRequestBase {
    <<__Override>>
    public async function authorize(
        Request $_request,
    ): Awaitable<AuthorizationDecision> {
        return AccessResponse::deny('foo');
    }
}

final class FoundationTestFormRequestPassesWithResponseStub
    extends FormRequest<dict<arraykey, mixed>> {
    <<__Override>>
    public async function authorize(
        Request $_request,
    ): Awaitable<AuthorizationDecision> {
        return AccessResponse::allow('baz');
    }

    <<__Override>>
    public function validate(Request $request): dict<arraykey, mixed> {
        return $this->getValidatorInstance($request)->validated();
    }
}

final class FoundationTestFormRequestHooks
    extends FormRequest<dict<arraykey, mixed>> {
    <<__Override>>
    protected function prepareForValidation(Request $_request): void {
        $this->replace(dict['name' => 'Taylor']);
    }

    <<__Override>>
    protected function passedValidation(Request $_request): void {
        $this->replace(dict['name' => 'Adam']);
    }

    <<__Override>>
    public function validate(Request $request): dict<arraykey, mixed> {
        $validator = $this->getValidatorInstance($request);
        $validator->field('name', vec[Validator::required()]);
        return $validator->validated();
    }
}

final class FoundationTestFormRequestMessagesStub
    extends FormRequest<dict<arraykey, mixed>> {
    <<__Override>>
    public function messages(): dict<string, string> {
        return dict['name.required' => 'Your :attribute is needed.'];
    }

    <<__Override>>
    public function attributes(): dict<string, string> {
        return dict['name' => 'full name'];
    }

    <<__Override>>
    public function validate(Request $request): dict<arraykey, mixed> {
        $validator = $this->getValidatorInstance($request);
        $validator->field('name', 'required');
        return $validator->validated();
    }
}

<<__EntryPoint>>
async function laravel_foundation_form_request_test(): Awaitable<void> {
    await (new FoundationFormRequestTest())->run();
}
