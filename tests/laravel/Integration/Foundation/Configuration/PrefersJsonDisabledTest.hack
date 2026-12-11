namespace Hacklar\Test\Laravel\Integration\Foundation\Configuration;

use type HackCompat\Handler;
use type Illuminate\Auth\{AuthManager, GenericUser};
use type Illuminate\Auth\Middleware\Authenticate;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\UrlGenerator;

/**
 * Port of laravel/framework tests/Integration/Foundation/Configuration/PrefersJsonDisabledTest.php.
 *
 * Hack differences: the application is configured with
 * prefersJsonResponses(false) rather than a bare withMiddleware(). The
 * protected route builds Authenticate over an AuthManager whose only guard
 * never signs anyone in.
 */
final class PrefersJsonDisabledTest
    extends \Illuminate\Foundation\Testing\TestCase {
    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = Application::configure((string)\sys_get_temp_dir())
            ->prefersJsonResponses(false)
            ->create();
        $app->instance<UrlGenerator>(
            new UrlGenerator('http://localhost', \HH\Lib\Str\repeat('k', 32)),
        );
        return $app;
    }

    public async function testPlainStringRouteReturnsHtmlUnderWildcardAcceptWhenDisabled(
    ): Awaitable<void> {
        $this->app()
            ->router()
            ->get('/plain', async $_ ==> new Response('hello'));

        (await $this->get('/plain', dict['Accept' => '*/*']))
            ->assertOk()
            ->assertSee('hello')
            ->assertHeader('Content-Type', 'text/html; charset=UTF-8');
    }

    public async function testUnauthenticatedWildcardStillRedirectsWhenDisabled(
    ): Awaitable<void> {
        $router = $this->app()->router();
        $router->get('/login', async $_ ==> new Response('login page'))
            ->name('login');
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
        $router->get('/protected', async $_ ==> new Response('secret'))
            ->middleware(vec[
                (Request $request, Handler $next) ==>
                    $authenticate->handle($request, $next),
            ]);

        (await $this->get('/protected', dict['Accept' => '*/*']))
            ->assertRedirect();
    }
}

<<__EntryPoint>>
async function laravel_integration_foundation_configuration_prefers_json_disabled_test(
): Awaitable<void> {
    await (new PrefersJsonDisabledTest())->run();
}
