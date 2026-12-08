namespace Hacklar\Test\Laravel\Integration\Routing;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Foundation\Http\FormRequest;
use type Illuminate\Http\{Request, Response};

/**
 * Port of laravel/framework tests/Integration/Routing/PreviousUrlTest.php.
 *
 * The test application registers no session, which is what Laravel's
 * test gets by removing the SessionServiceProvider. The form request is
 * typed and bound with postForm(); its rules are given to the validator.
 */
final class PreviousUrlTest extends ApplicationTestCase {
    public async function testPreviousUrlWithoutSession(): Awaitable<void> {
        $this->app
            ->router()
            ->postForm(
                '/previous-url',
                new PreviousUrlTestDummyFormRequest(),
                async ($_request, $_validated) ==> new Response('OK'),
            );

        $response = await $this->postJson('/previous-url');

        self::assertSame(422, $response->status());
    }
}

final class PreviousUrlTestDummyFormRequest
    extends FormRequest<dict<arraykey, mixed>> {
    <<__Override>>
    public function validate(Request $request): dict<arraykey, mixed> {
        $validator = $this->getValidatorInstance($request);
        $validator->addRules(dict['foo' => vec['required', 'string']]);
        return $validator->validated();
    }
}

<<__EntryPoint>>
async function laravel_integration_routing_previous_url_test(
): Awaitable<void> {
    await (new PreviousUrlTest())->run();
}
