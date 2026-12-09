namespace Hacklar\Test\Laravel\Integration\Foundation\Configuration;

use type Illuminate\Auth\{AuthManager, GenericUser};
use type Illuminate\Auth\Middleware\Authenticate;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{JsonResponse, Request, Response};
use type Illuminate\Routing\UrlGenerator;
use type Illuminate\Validation\ValidationException;
use type HackCompat\Handler;

/**
 * Port of laravel/framework tests/Integration/Foundation/Configuration/PrefersJsonTest.php.
 *
 * Hack differences: routes return typed responses, so the array route
 * returns a JsonResponse. The unauthenticated case builds Authenticate
 * over an AuthManager whose only guard never signs anyone in.
 * Left out: testRequirePasswordMiddlewareReturnsJsonUnderWildcardAccept
 * and testEnsureEmailIsVerifiedMiddlewareReturnsJsonUnderWildcardAccept
 * (both middleware answer by Accept negotiation through the session and
 * verification services, covered in the Auth middleware ports).
 */
final class PrefersJsonTest extends \Illuminate\Foundation\Testing\TestCase {
    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = Application::configure((string)\sys_get_temp_dir())
            ->prefersJsonResponses()
            ->create();
        $app->instance<UrlGenerator>(
            new UrlGenerator('http://localhost', \HH\Lib\Str\repeat('k', 32)),
        );
        return $app;
    }

    public async function testArrayRouteReturnsJsonUnderWildcardAccept(
    ): Awaitable<void> {
        $this->app()
            ->router()
            ->get(
                '/payload',
                async $_ ==> new JsonResponse(dict['message' => 'hello']),
            );

        (await $this->get('/payload', dict['Accept' => '*/*']))
            ->assertOk()
            ->assertHeader('Content-Type', 'application/json')
            ->assertExactJson(dict['message' => 'hello']);
    }

    public async function testThrownExceptionRendersAsJsonUnderWildcardAccept(
    ): Awaitable<void> {
        $this->app()
            ->router()
            ->get('/boom', async $_ ==> {
                throw new \Exception('boom');
            });

        (await $this->get('/boom', dict['Accept' => '*/*']))
            ->assertInternalServerError()
            ->assertHeader('Content-Type', 'application/json')
            ->assertJsonStructure(vec['message']);
    }

    public async function testUnauthenticatedRouteReturnsJsonUnderWildcardAccept(
    ): Awaitable<void> {
        $auth = new AuthManager<GenericUser>(
            'web',
            dict['web' => shape('driver' => 'nobody')],
        );
        $auth->viaRequest(
            'nobody',
            async ($_request, $_provider) ==> null,
            $user ==> (string)$user->getAuthIdentifier(),
        );
        $authenticate = new Authenticate<GenericUser>($auth);
        $this->app()
            ->router()
            ->get('/protected', async $_ ==> new Response('secret'))
            ->middleware(vec[
                (Request $request, Handler $next) ==>
                    $authenticate->handle($request, $next),
            ]);

        (await $this->get('/protected', dict['Accept' => '*/*']))
            ->assertUnauthorized()
            ->assertHeader('Content-Type', 'application/json')
            ->assertJson(dict['message' => 'Unauthenticated.']);
    }

    public async function testValidationExceptionRendersAsJsonUnderWildcardAccept(
    ): Awaitable<void> {
        $this->app()
            ->router()
            ->get('/validate', async $_ ==> {
                throw ValidationException::withMessages(
                    dict['email' => vec['The email field is required.']],
                );
            });

        (await $this->get('/validate', dict['Accept' => '*/*']))
            ->assertStatus(422)
            ->assertHeader('Content-Type', 'application/json')
            ->assertJsonValidationErrors(
                dict['email' => 'The email field is required.'],
            );
    }

    public async function testExplicitHtmlAcceptHeaderStillReceivesHtml(
    ): Awaitable<void> {
        $this->app()
            ->router()
            ->get('/plain', async $_ ==> new Response('hello'));

        (await $this->get('/plain', dict['Accept' => 'text/html']))
            ->assertOk()
            ->assertSee('hello')
            ->assertHeader('Content-Type', 'text/html; charset=UTF-8');
    }
}

<<__EntryPoint>>
async function laravel_integration_foundation_configuration_prefers_json_test(
): Awaitable<void> {
    await (new PrefersJsonTest())->run();
}
