namespace Hacklar\Test\Laravel\Integration\Routing;

use type HackCompat\Handler;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Http\FormRequest;
use type Illuminate\Foundation\Http\Middleware\HandlePrecognitiveRequests;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\UrlGenerator;
use type Illuminate\Validation\Validator;

/**
 * Port of laravel/framework tests/Integration/Routing/PrecognitionTest.php.
 *
 * Hack differences: HandlePrecognitiveRequests is a middleware closure on
 * each route; a precognitive request skips the route action (Laravel swaps
 * the route dispatchers) and a form route validates its FormRequest
 * first. Rules are typed Validator rules: the fixtures' integer and string
 * rules are text and email rules here, and the error keys (not the
 * messages, which are worded differently) are compared.
 * Left out: the precognitive() helper cases
 * (testItReturnsTheEmptyResponseWhenNotBailing,
 * testItCanBailDuringPrecognitionRequest,
 * testItAppliesHeadersWhenExceptionThrownInPrecognition,
 * testItCanReturnValuesFromPrecognitionClosure,
 * testItCanBailWithResponseDuringNormalRequest,
 * testArbitraryBailResponseIsParsedToResponse,
 * testItAppendsAnAdditionalVaryHeaderInsteadOfReplacingAnyExistingVaryHeaders):
 * there is no precognitive() helper; the controller validate()/
 * validateWithBag() and $request->validate() cases
 * (testClientCanSpecifyInputsToValidateWhenUsing*,
 * testItStopsExecution*, testItContinuesExecution*,
 * testItCanFilterRulesWithEscapedDots*): validation is the route's
 * FormRequest; testItCanExcludeValidationRulesWhenPrecognitiveWithFormRequest
 * and testItRunsExcludedRulesWhenNotPrecognitiveForFormRequest (no
 * isPrecognitive()-dependent rule sets in the typed rules);
 * testItAppliesHeadersWhenFlowControlExceptionIsThrown (Authorize takes a
 * typed gate, covered by Auth/AuthorizeMiddlewareTest);
 * testItDoesNotSetLastUrl (no previous-URL session write);
 * testItAppendsVaryHeaderToSymfonyResponse and
 * testItAppendsPrecognitionHeaderToSymfonyResponse (one response type);
 * testItRestoresOriginalDispatcherBindingsAfterPrecognitiveRequest (no
 * dispatcher bindings to restore).
 * The wildcard groups above, by name:
 * testClientCanSpecifyInputsToValidateWhenUsingControllerValidate,
 * testClientCanSpecifyInputsToValidateWhenUsingControllerValidateWithBag,
 * testClientCanSpecifyInputsToValidateWhenUsingRequestValidate,
 * testClientCanSpecifyInputsToValidateWhenUsingRequestValidateWithBag,
 * testClientCanSpecifyInputsToValidateWhenUsingControllerValidateWithPassingArrayOfRules,
 * testItStopsExecutionAfterSuccessfulValidationWithValidationFilteringAndFormRequest,
 * testItStopsExecutionAfterFailedValidationWithNestedValidationFilteringUsingFormRequest,
 * testItStopsExecutionAfterFailedValidationWithNestedValidationFilteringUsingRequestValidate,
 * testItStopsExecutionAfterFailedValidationWithNestedValidationFilteringUsingControllerValidate,
 * testItStopsExecutionAfterFailedValidationWithNestedValidationFilteringUsingControllerValidateWith,
 * testItCanPassValidationForEscapedDotsAfterFilteringWithPrecognition,
 * testItCanFilterRulesWithEscapedDotsUsingFormRequest,
 * testItCanFilterRulesWithEscapedDotsWhenUsingRequestValidate,
 * testItCanFilterRulesWithEscapedDotsWhenUsingControllerValidate,
 * testItCanFilterRulesWithEscapedDotsWhenUsingControllerValidateWith,
 * testItContinuesExecutionAfterSuccessfulValidationWithoutValidationFilteringAndFormRequest,
 * testItStopsExecutionAfterSuccessfulValidationWithValidationFilteringAndControllerValidate,
 * testItContinuesExecutionAfterSuccessfulValidationWithoutValidationFilteringAndControllerValidate,
 * testItStopsExecutionAfterSuccessfulValidationWithValidationFilteringAndControllerValidateWithBag,
 * testItContinuesExecutionAfterSuccessfulValidationWithoutValidationFilteringAndControllerValidateWithBag,
 * testItStopsExecutionAfterSuccessfulValidationWithValidationFilteringAndControllerValidateWith,
 * testItContinuesExecutionAfterSuccessfulValidationWithoutValidationFilteringAndControllerValidateWithXXXX,
 * testItStopsExecutionAfterSuccessfulValidationWithValidationFilteringAndControllerValidateWithPassingValidator,
 * testItContinuesExecutionAfterSuccessfulValidationWithoutValidationFilteringAndControllerValidateWithPassingValidator,
 * testItStopsExecutionAfterSuccessfulValidationWithValidationFilteringAndRequestValidate,
 * testItContinuesExecutionAfterSuccessfulValidationWithoutValidationFilteringAndRequestValidate.
 */
final class PrecognitionTest extends \Illuminate\Foundation\Testing\TestCase {
    private ?Request $lastRequest = null;

    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = Application::configure((string)\sys_get_temp_dir())->create();
        $app->instance<UrlGenerator>(
            new UrlGenerator('http://localhost', \HH\Lib\Str\repeat('k', 32)),
        );
        return $app;
    }

    private function precognitive(): (function(
        Request,
        Handler,
    ): Awaitable<Response>) {
        $middleware = new HandlePrecognitiveRequests();
        return async ($request, $next) ==> {
            $this->lastRequest = $request;
            return await $middleware->handle($request, $next);
        };
    }

    private static function failingAction(): (function(
        Request,
    ): Awaitable<Response>) {
        return async (Request $_): Awaitable<Response> ==> {
            self::fail('The route action must not run.');
        };
    }

    private function form(): void {
        $this->app()
            ->router()
            ->postForm(
                '/test-route',
                new PrecognitionTestRequest(),
                async ($_request, $_input) ==> new Response('action', 200),
            )
            ->middleware(vec[$this->precognitive()]);
    }

    public async function testItDoesntInvokeControllerMethodByDefault(
    ): Awaitable<void> {
        $this->app()
            ->router()
            ->get('/test-route', self::failingAction())
            ->middleware(vec[$this->precognitive()]);

        $response =
            await $this->get('/test-route', dict['Precognition' => 'true']);

        $response->assertNoContent();
        $response->assertHeader('Precognition-Success', 'true');
    }

    public async function testItDoesntInvokeCallableControllerByDefault(
    ): Awaitable<void> {
        $resolved = new \HH\Lib\Ref(false);
        $this->app()
            ->router()
            ->get('/test-route', async $_ ==> {
                $resolved->value = true;
                return new Response('', 500);
            })
            ->middleware(vec[$this->precognitive()]);

        $response =
            await $this->get('/test-route', dict['Precognition' => 'true']);

        $response->assertNoContent();
        $response->assertHeader('Precognition-Success', 'true');
        self::assertFalse($resolved->value);
    }

    public async function testItCanCheckPrecognitiveStateOnTheRequest(
    ): Awaitable<void> {
        $this->app()
            ->router()
            ->get('/test-route', async $_ ==> new Response('', 200))
            ->middleware(vec[$this->precognitive()]);

        await $this->get('/test-route');
        self::assertFalse($this->lastRequest?->isPrecognitive() ?? true);

        await $this->get('/test-route', dict['Precognition' => 'true']);
        self::assertTrue($this->lastRequest?->isPrecognitive() ?? false);
    }

    public async function testClientCanSpecifyInputToValidate(
    ): Awaitable<void> {
        $this->form();

        $response = await $this->postJson(
            '/test-route',
            dict[
                'optional_email_1' => 'foo',
                'optional_email_2' => 'foo',
            ],
            dict[
                'Precognition' => 'true',
                'Precognition-Validate-Only' =>
                    'optional_email_1,optional_email_2',
            ],
        );

        $response->assertStatus(422);
        $response->assertHeaderMissing('Precognition-Success');
        self::assertSame(
            vec['optional_email_1', 'optional_email_2'],
            self::errorKeys($response->json()),
        );
    }

    public async function testClientCanSpecifyNoInputsToValidate(
    ): Awaitable<void> {
        $this->form();

        $response = await $this->postJson(
            '/test-route',
            dict[
                'optional_email_1' => 'foo',
                'optional_email_2' => 'foo',
            ],
            dict['Precognition' => 'true', 'Precognition-Validate-Only' => ''],
        );

        $response->assertNoContent();
        $response->assertHeader('Precognition-Success', 'true');
    }

    public async function testItCanValidateNestedArrayWithWildcard(
    ): Awaitable<void> {
        $this->form();

        $response = await $this->postJson(
            '/test-route',
            dict[
                'users' =>
                    vec[dict['email' => 'invalid'], dict['email' => 'a@b.co']],
            ],
            dict[
                'Precognition' => 'true',
                'Precognition-Validate-Only' => 'users.*.email',
            ],
        );

        $response->assertStatus(422);
        $response->assertHeaderMissing('Precognition-Success');
        self::assertSame(
            vec['users.0.email'],
            self::errorKeys($response->json()),
        );
    }

    public async function testItCanValidateArrayWithWildcard(
    ): Awaitable<void> {
        $this->form();
        $response = await $this->postJson(
            '/test-route',
            dict['raw_array' => vec[123, 'someString']],
            dict[
                'Precognition' => 'true',
                'Precognition-Validate-Only' => 'raw_array.*',
            ],
        );
        $response->assertStatus(422);
        $response->assertHeaderMissing('Precognition-Success');
        self::assertSame(
            vec['raw_array.0'],
            self::errorKeys($response->json()),
        );
    }

    public async function testItCanValidateNestedObjectFieldsWithWildcard(
    ): Awaitable<void> {
        $this->form();
        $response = await $this->postJson(
            '/test-route',
            dict['profile' => dict['username' => 123, 'email' => 'invalid']],
            dict[
                'Precognition' => 'true',
                'Precognition-Validate-Only' => 'profile.*',
            ],
        );
        $response->assertStatus(422);
        self::assertSame(
            vec['profile.username', 'profile.email'],
            self::errorKeys($response->json()),
        );
    }

    public async function testItDoesNotMatchWildcardAgainstOtherRootKeys(
    ): Awaitable<void> {
        $this->form();
        $response = await $this->postJson(
            '/test-route',
            dict[
                'user' => dict['name' => 123],
                'email' => 'not-an-email',
                'name' => 123,
            ],
            dict[
                'Precognition' => 'true',
                'Precognition-Validate-Only' => 'user.*',
            ],
        );
        $response->assertStatus(422);
        self::assertSame(vec['user.name'], self::errorKeys($response->json()));
    }

    public async function testItCanValidateAllNestedFieldsWithDoubleWildcard(
    ): Awaitable<void> {
        $this->form();
        $response = await $this->postJson(
            '/test-route',
            dict['users' => vec[dict['name' => 123, 'email' => 'invalid']]],
            dict[
                'Precognition' => 'true',
                'Precognition-Validate-Only' => 'users,users.*.*',
            ],
        );
        $response->assertStatus(422);
        self::assertSame(
            vec['users.0.name', 'users.0.email'],
            self::errorKeys($response->json()),
        );
    }

    public async function testItDoesNotMatchWildcardAcrossSegments(
    ): Awaitable<void> {
        $this->form();

        $response = await $this->postJson(
            '/test-route',
            dict['users' => vec[dict['email' => 'invalid']]],
            dict[
                'Precognition' => 'true',
                'Precognition-Validate-Only' => 'users.*',
            ],
        );

        $response->assertNoContent();
        $response->assertHeader('Precognition-Success', 'true');
    }

    public async function testItCanValidateSpecificIndexWithoutWildcard(
    ): Awaitable<void> {
        $this->form();

        $response = await $this->postJson(
            '/test-route',
            dict[
                'users' => vec[
                    dict['email' => 'invalid'],
                    dict['email' => 'also-invalid'],
                ],
            ],
            dict[
                'Precognition' => 'true',
                'Precognition-Validate-Only' => 'users.1.email',
            ],
        );

        $response->assertStatus(422);
        self::assertSame(
            vec['users.1.email'],
            self::errorKeys($response->json()),
        );
    }

    public async function testSpacesAreImportantInValidationFilterLogicForJsonRequests(
    ): Awaitable<void> {
        $this->form();

        $response = await $this->postJson(
            '/test-route',
            dict[' input with spaces ' => 'foo'],
            dict[
                'Precognition' => 'true',
                'Precognition-Validate-Only' => ' input with spaces ',
            ],
        );

        $response->assertStatus(422);
        self::assertSame(
            vec[' input with spaces '],
            self::errorKeys($response->json()),
        );
    }

    public async function testVaryHeaderIsAppliedToNonPrecognitionResponses(
    ): Awaitable<void> {
        $this->app()
            ->router()
            ->get('/test-route', async $_ ==> new Response('ok', 200))
            ->middleware(vec[$this->precognitive()]);

        $response = await $this->get('/test-route');

        $response->assertOk();
        $response->assertContent('ok');
        $response->assertHeader('Vary', 'Precognition');
        $response->assertHeaderMissing('Precognition-Success');
    }

    public async function testItCanNoContentWhileAlsoNotBeingPrecognitive(
    ): Awaitable<void> {
        $this->app()
            ->router()
            ->get('/test-route', async $_ ==> new Response('', 200))
            ->middleware(vec[
                $this->precognitive(),
                async (Request $_request, Handler $_next) ==>
                    new Response('', 204),
            ]);

        $response =
            await $this->get('/test-route', dict['Precognition' => 'true']);

        $response->assertNoContent();
        $response->assertHeader('Precognition', 'true');
        $response->assertHeaderMissing('Precognition-Success');
    }

    private static function errorKeys(mixed $json): vec<arraykey> {
        $errors = $json is dict<_, _> ? ($json['errors'] ?? null) : null;
        return $errors is dict<_, _> ? \HH\Lib\Vec\keys($errors) : vec[];
    }
}

final class PrecognitionTestRequest extends FormRequest<null> {
    <<__Override>>
    public function validate(Request $request): null {
        $validator = $this->getValidatorInstance($request);
        $validator->field('required_email', vec[Validator::required()]);
        $validator->field('optional_email_1', Validator::email());
        $validator->field('optional_email_2', Validator::email());
        $validator->field('users.*.name', Validator::text(255));
        $validator->field('users.*.email', Validator::email());
        $validator->field('raw_array.*', Validator::text(255));
        $validator->field('profile.username', Validator::text(255));
        $validator->field('profile.email', Validator::email());
        $validator->field('user.name', Validator::text(255));
        $validator->field('email', Validator::email());
        $validator->field('name', Validator::text(255));
        $validator->field(' input with spaces ', Validator::email());
        $validator->validated();
        return null;
    }
}

<<__EntryPoint>>
async function laravel_integration_routing_precognition_test(
): Awaitable<void> {
    await (new PrecognitionTest())->run();
}
