namespace Hacklar\Test\Laravel\Foundation;

use namespace HH\Lib\Vec;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\Access\{
    AuthorizationDecision,
    AuthorizationException,
    Response as AccessResponse,
};
use type Illuminate\Foundation\Http\FormRequest;
use type Illuminate\Foundation\Http\Attributes\{
    ErrorBag,
    FailOnUnknownFields,
    StopOnFirstFailure,
};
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
 * - The FailOnUnknownFields stubs declare their rules with field() calls;
 *   the fields the validator has rules for are the known fields.
 *
 * Left out:
 * - validated('key'): validated() is the typed value validate() returns,
 *   not a dict to read keys from.
 * - The redirector and route attribute tests (testAttributesAreInherited*,
 *   testChild*Override*): they need Laravel's Redirector and URL generator
 *   mocks; the attributes are covered by tests/validation_exception.hack.
 * - testValidatedMethodNotValidateTwice: validated() validates the request
 *   it is given each time.
 * - testAfterMethod and testRequestWithGetRules: they rely on rules()
 *   and the container's method injection.
 *
 * Left out by name:
 * - validated('key') and nested validated() projections (validated() is the
 *   typed value validate() returns, not a dict to read keys from):
 *   testValidatedMethodReturnsTheValidatedDataNestedChildRules,
 *   testValidatedMethodReturnsTheValidatedDataNestedArrayRules,
 *   testValidatedMethodReturnsOnlyRequestedValidatedData,
 *   testValidatedMethodReturnsOnlyRequestedNestedValidatedData.
 * - Redirector and route attribute inheritance (Laravel's Redirector and URL
 *   generator mocks; covered by tests/validation_exception.hack):
 *   testAttributesAreInheritedFromParentRequest,
 *   testChildAttributesOverrideParentAttributes,
 *   testChildPropertiesOverrideParentAttributes.
 * - A request without a rules() method (the typed form request declares its
 *   validator): testRequestCanPassWithoutRulesMethod.
 * - failOnUnknownFields with confirmation fields, a Validation rule-set
 *   behaviour left to the Validation port:
 *   testFailOnUnknownFieldsRejectsConfirmationFieldsWithoutConfirmedRule.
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
        self::assertSame(' Taylor ', $form->string('name')->toString());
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

    <<__Override>>
    protected function tearDown(): void {
        FormRequest::flushState();
    }

    private static function postRequest(
        dict<arraykey, mixed> $payload,
    ): Request {
        return Request::create('/', 'POST', $payload);
    }

    // The error keys a failed validation reports, or null when it passes.
    private static async function errorKeys(
        FormRequest<dict<arraykey, mixed>> $form,
        Request $request,
    ): Awaitable<?vec<string>> {
        try {
            await $form->validateResolved($request);
            return null;
        } catch (ValidationException $exception) {
            return Vec\map(
                $exception->validator->errors()->keys(),
                $key ==> (string)$key,
            );
        }
    }

    public async function testFailOnUnknownFieldsRejectsExtraInputWhenEnabledOnRequest(
    ): Awaitable<void> {
        $keys = await self::errorKeys(
            new FoundationTestFormRequestFailOnUnknownFieldsStub(),
            self::postRequest(
                dict['name' => 'Taylor', 'unexpected' => 'value'],
            ),
        );

        self::assertSame(vec['unexpected'], $keys);
    }

    public async function testFailOnUnknownFieldsAllowsExtraInputWhenExplicitlyDisabledOnRequest(
    ): Awaitable<void> {
        self::assertEquals(
            dict['name' => 'Taylor'],
            await (new FoundationTestFormRequestSkipUnknownFieldsFailureStub())
                ->validated(
                    self::postRequest(
                        dict['name' => 'Taylor', 'with' => 'extras'],
                    ),
                ),
        );
    }

    public async function testFailOnUnknownFieldsEnabledViaFailOnUnknownFieldsStaticMethod(
    ): Awaitable<void> {
        FormRequest::failOnUnknownFields();

        $keys = await self::errorKeys(
            new FoundationTestFormRequestStub(),
            self::postRequest(
                dict['name' => 'Taylor', 'unexpected' => 'value'],
            ),
        );

        self::assertSame(vec['unexpected'], $keys);
    }

    public async function testFailOnUnknownFieldsWorksWhenRequestDoesNotDefineRulesMethod(
    ): Awaitable<void> {
        FormRequest::failOnUnknownFields();

        $keys = await self::errorKeys(
            new FoundationTestFormRequestPassesWithResponseStub(),
            self::postRequest(dict['unexpected' => 'value']),
        );

        self::assertSame(vec['unexpected'], $keys);
    }

    public async function testFailOnUnknownFieldsAttributeOverridesGlobalStatic(
    ): Awaitable<void> {
        FormRequest::failOnUnknownFields();

        self::assertEquals(
            dict['name' => 'Taylor'],
            await (new FoundationTestFormRequestSkipUnknownFieldsFailureStub())
                ->validated(
                    self::postRequest(
                        dict['name' => 'Taylor', 'with' => 'extras'],
                    ),
                ),
        );
    }

    public async function testFailOnUnknownFieldsAllowsKeysMatchingWildcardRules(
    ): Awaitable<void> {
        $keys = await self::errorKeys(
            new FoundationTestFormRequestFailOnUnknownFieldsRulesStub(
                dict['items.*.id' => vec['required']],
            ),
            self::postRequest(dict[
                'items' => vec[
                    dict['id' => 1, 'name' => 'a'],
                    dict['id' => 2, 'name' => 'b'],
                ],
            ]),
        );

        self::assertContains('items.0.name', $keys ?? vec[]);
    }

    public async function testFailOnUnknownFieldsPassesForInputMatchingWildcardRulesOnly(
    ): Awaitable<void> {
        $payload = dict['items' => vec[dict['id' => 1], dict['id' => 2]]];

        self::assertEquals(
            $payload,
            await (
                new FoundationTestFormRequestFailOnUnknownFieldsRulesStub(
                    dict['items.*.id' => vec['required']],
                )
            )->validated(self::postRequest($payload)),
        );
    }

    public async function testFailOnUnknownFieldsWildcardMatchesSingleSegmentOnly(
    ): Awaitable<void> {
        $keys = await self::errorKeys(
            new FoundationTestFormRequestFailOnUnknownFieldsRulesStub(
                dict['items.*' => vec['array']],
            ),
            self::postRequest(dict['items' => vec[dict['name' => 'a']]]),
        );

        self::assertSame(vec['items.0.name'], $keys);
    }

    public async function testFailOnUnknownFieldsRejectsLiteralDottedKeysOnlyMatchingNestedRules(
    ): Awaitable<void> {
        $keys = await self::errorKeys(
            new FoundationTestFormRequestFailOnUnknownFieldsRulesStub(
                dict['profile.name' => vec['sometimes', 'integer']],
            ),
            self::postRequest(dict['profile.name' => 'not-an-integer']),
        );

        self::assertContains('profile.name', $keys ?? vec[]);
    }

    public async function testFailOnUnknownFieldsRejectsLiteralDottedKeysOnlyMatchingWildcardRules(
    ): Awaitable<void> {
        $keys = await self::errorKeys(
            new FoundationTestFormRequestFailOnUnknownFieldsRulesStub(
                dict['items.*.id' => vec['sometimes', 'integer']],
            ),
            self::postRequest(dict['items.0.id' => 'not-an-integer']),
        );

        self::assertContains('items.0.id', $keys ?? vec[]);
    }

    public async function testFailOnUnknownFieldsAllowsLiteralDottedKeysMatchingEscapedDotRules(
    ): Awaitable<void> {
        self::assertEquals(
            dict['profile.name' => 'Taylor'],
            await (
                new FoundationTestFormRequestFailOnUnknownFieldsRulesStub(
                    dict['profile\.name' => vec['sometimes', 'string']],
                )
            )->validated(self::postRequest(dict['profile.name' => 'Taylor'])),
        );
    }

    public async function testFailOnUnknownFieldsAllowsNestedKeysContainingLiteralDotsMatchingWildcardRules(
    ): Awaitable<void> {
        self::assertEquals(
            dict['items' => dict['a.b' => 5]],
            await (
                new FoundationTestFormRequestFailOnUnknownFieldsRulesStub(
                    dict['items.*' => vec['sometimes', 'integer']],
                )
            )->validated(self::postRequest(dict['items' => dict['a.b' => 5]])),
        );
    }

    public async function testFailOnUnknownFieldsChecksRequestPayloadWhenValidationDataIsOverridden(
    ): Awaitable<void> {
        $keys = await self::errorKeys(
            new FoundationTestFormRequestFailOnUnknownFieldsValidationDataOverrideStub(),
            self::postRequest(
                dict['name' => 'Taylor', 'unexpected' => 'value'],
            ),
        );

        self::assertSame(vec['unexpected'], $keys);
    }

    public async function testFailOnUnknownFieldsRejectsMultipleUnknownKeys(
    ): Awaitable<void> {
        $keys = await self::errorKeys(
            new FoundationTestFormRequestFailOnUnknownFieldsStub(),
            self::postRequest(dict[
                'name' => 'Taylor',
                'role' => 'admin',
                'profile' => dict['is_admin' => true],
            ]),
        );

        self::assertSame(vec['role', 'profile.is_admin'], $keys);
    }

    public async function testFailOnUnknownFieldsRejectsUnknownNestedSibling(
    ): Awaitable<void> {
        $keys = await self::errorKeys(
            new FoundationTestFormRequestFailOnUnknownFieldsRulesStub(
                dict['user.name' => vec['required']],
            ),
            self::postRequest(
                dict['user' => dict['name' => 'Taylor', 'role' => 'admin']],
            ),
        );

        self::assertSame(vec['user.role'], $keys);
    }

    public async function testFailOnUnknownFieldsUsesPreparedInput(
    ): Awaitable<void> {
        self::assertEquals(
            dict['name' => 'Taylor'],
            await (
                new FoundationTestFormRequestFailOnUnknownFieldsPrepareForValidationStub()
            )->validated(self::postRequest(dict['full_name' => 'Taylor'])),
        );
    }

    public async function testFailOnUnknownFieldsStillRunsWithStopOnFirstFailureAttribute(
    ): Awaitable<void> {
        $keys = await self::errorKeys(
            new FoundationTestFormRequestFailOnUnknownFieldsStopOnFirstFailureStub(),
            self::postRequest(dict['unexpected' => 'value']),
        );

        self::assertContains('unexpected', $keys ?? vec[]);
    }

    public async function testFailOnUnknownFieldsIgnoresQueryParametersOnGetRequests(
    ): Awaitable<void> {
        FormRequest::failOnUnknownFields();

        self::assertEquals(
            dict[],
            await (new FoundationTestFormRequestPassesWithResponseStub())
                ->validated(
                    Request::create('/?page=1&signature=abc123', 'GET'),
                ),
        );
    }

    public async function testFailOnUnknownFieldsIgnoresCsrfTokenAndMethodFields(
    ): Awaitable<void> {
        FormRequest::failOnUnknownFields();

        self::assertEquals(
            dict['name' => 'Taylor'],
            await (new FoundationTestFormRequestStub())->validated(
                self::postRequest(
                    dict[
                        '_token' => 'token',
                        '_method' => 'PUT',
                        'name' => 'Taylor',
                    ],
                ),
            ),
        );
    }

    public async function testFailOnUnknownFieldsStillRejectsUnknownFieldsAlongsideCsrfTokenAndMethodFields(
    ): Awaitable<void> {
        FormRequest::failOnUnknownFields();

        $keys = await self::errorKeys(
            new FoundationTestFormRequestStub(),
            self::postRequest(dict[
                '_token' => 'token',
                '_method' => 'PUT',
                'name' => 'Taylor',
                'unexpected' => 'value',
            ]),
        );

        self::assertSame(vec['unexpected'], $keys);
    }

    public async function testFailOnUnknownFieldsAllowsConfirmationFieldsWhenBaseFieldIsConfirmed(
    ): Awaitable<void> {
        FormRequest::failOnUnknownFields();

        self::assertEquals(
            dict['password' => 'secret123'],
            await (
                new FoundationTestFormRequestFailOnUnknownFieldsRulesStub(
                    dict['password' => vec['required', 'confirmed']],
                )
            )->validated(self::postRequest(dict[
                'password' => 'secret123',
                'password_confirmation' => 'secret123',
            ])),
        );
    }

    public async function testSafeReturnsTheValidatedInput(): Awaitable<void> {
        $form = new FoundationTestFormRequestStub();
        await $form->validated(
            self::createRequest(
                dict['name' => 'specified', 'with' => 'extras'],
            ),
        );

        self::assertEquals(dict['name' => 'specified'], $form->safe()->all());
        self::assertEquals(
            dict['name' => 'specified'],
            $form->safe(vec['name', 'with'])->all(),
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

<<FailOnUnknownFields>>
final class FoundationTestFormRequestFailOnUnknownFieldsStub
    extends FoundationTestFormRequestBase {}

<<FailOnUnknownFields(false)>>
final class FoundationTestFormRequestSkipUnknownFieldsFailureStub
    extends FoundationTestFormRequestBase {}

// Laravel's wildcard, literal-dot, nested and confirmed stubs, with their
// rules given to the constructor.
<<FailOnUnknownFields>>
final class FoundationTestFormRequestFailOnUnknownFieldsRulesStub
    extends FormRequest<dict<arraykey, mixed>> {
    public function __construct(
        private dict<string, vec<\Hacklar\Rule>> $rules,
    ) {}

    <<__Override>>
    public function validate(Request $request): dict<arraykey, mixed> {
        $validator = $this->getValidatorInstance($request);
        foreach ($this->rules as $field => $rules)
            $validator->field($field, $rules);
        return $validator->validated();
    }
}

<<FailOnUnknownFields>>
final class FoundationTestFormRequestFailOnUnknownFieldsPrepareForValidationStub
    extends FoundationTestFormRequestBase {
    <<__Override>>
    protected function prepareForValidation(Request $_request): void {
        $this->replace(dict['name' => $this->input('full_name')]);
    }
}

<<StopOnFirstFailure, FailOnUnknownFields>>
final class FoundationTestFormRequestFailOnUnknownFieldsStopOnFirstFailureStub
    extends FoundationTestFormRequestBase {}

<<FailOnUnknownFields>>
final class FoundationTestFormRequestFailOnUnknownFieldsValidationDataOverrideStub
    extends FoundationTestFormRequestBase {
    <<__Override>>
    public function validationData(Request $request): dict<arraykey, mixed> {
        return dict['name' => $request->input('name')];
    }
}

<<__EntryPoint>>
async function laravel_foundation_form_request_test(): Awaitable<void> {
    await (new FoundationFormRequestTest())->run();
}
