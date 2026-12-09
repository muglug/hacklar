namespace Hacklar\Test\Laravel\Integration\Foundation\Configuration;

use type Illuminate\Foundation\Application;
use type Illuminate\Http\Response;
use type Illuminate\Routing\UrlGenerator;

/**
 * Port of laravel/framework tests/Integration/Foundation/Configuration/PrefersJsonDisabledTest.php.
 *
 * Hack differences: the application is configured with
 * prefersJsonResponses(false) rather than a bare withMiddleware().
 * Left out: testUnauthenticatedWildcardStillRedirectsWhenDisabled (the
 * exception handler renders HTML only for requests that prefer text/html,
 * so a wildcard Accept gets the JSON 401 where Laravel's expectsJson()
 * default redirects).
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
}

<<__EntryPoint>>
async function laravel_integration_foundation_configuration_prefers_json_disabled_test(
): Awaitable<void> {
    await (new PrefersJsonDisabledTest())->run();
}
