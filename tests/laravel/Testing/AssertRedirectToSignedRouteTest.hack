namespace Hacklar\Test\Laravel\Testing;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Http\{RedirectResponse, Response};
use type Illuminate\Routing\{Router, UrlGenerator};

/**
 * Port of laravel/framework
 * tests/Testing/AssertRedirectToSignedRouteTest.php.
 *
 * Hack differences:
 * - The application is ApplicationTestCase's rather than Testbench's.
 *   Routes are registered on its router with their leading slash, and
 *   the URL generator takes the router to resolve route names.
 * - The signing key is the one ApplicationTestCase gives the URL
 *   generator, not an app.key config value (defineEnvironment).
 * - A positional route parameter ('hello') is given by name, as route
 *   parameters are dict<string, string>.
 * - There are no facades to reset in tearDown.
 */
final class AssertRedirectToSignedRouteTest extends ApplicationTestCase {
    private ?Router $router = null;
    private ?UrlGenerator $urlGenerator = null;

    <<__Override>>
    protected function setUp(): void {
        $router = $this->app->router();
        $this->router = $router;
        $ok = async $_ ==> new Response('ok');
        $router->get('/signed-route', $ok)->name('signed-route');
        $router->get('/signed-route-with-param/{param}', $ok)
            ->name('signed-route-with-param');
        $this->urlGenerator = $this->app->get<UrlGenerator>();
    }

    private function redirectToSigned(
        string $name,
        dict<string, string> $parameters = dict[],
    ): RedirectResponse {
        return new RedirectResponse(
            ($this->urlGenerator as nonnull)
                ->signedRoute($this->router as nonnull, $name, $parameters),
        );
    }

    public async function testAssertRedirectToSignedRouteWithoutRouteName(
    ): Awaitable<void> {
        ($this->router as nonnull)->get(
            '/test-route',
            async $_ ==> $this->redirectToSigned('signed-route'),
        );
        (await $this->get('test-route'))->assertRedirectToSignedRoute();
    }

    public async function testAssertRedirectToSignedRouteWithRouteName(
    ): Awaitable<void> {
        ($this->router as nonnull)->get(
            '/test-route',
            async $_ ==> $this->redirectToSigned('signed-route'),
        );
        (await $this->get('test-route'))
            ->assertRedirectToSignedRoute('signed-route');
    }

    public async function testAssertRedirectToSignedRouteWithRouteNameAndParams(
    ): Awaitable<void> {
        $router = $this->router as nonnull;
        $router->get(
            '/test-route',
            async $_ ==> $this->redirectToSigned(
                'signed-route-with-param',
                dict['param' => 'hello'],
            ),
        );
        $router->get(
            '/test-route-with-extra-param',
            async $_ ==> $this->redirectToSigned(
                'signed-route-with-param',
                dict['param' => 'foo', 'extra' => 'another'],
            ),
        );
        (await $this->get('test-route'))->assertRedirectToSignedRoute(
            'signed-route-with-param',
            dict['param' => 'hello'],
        );
        (await $this->get('test-route-with-extra-param'))
            ->assertRedirectToSignedRoute(
                'signed-route-with-param',
                dict['param' => 'foo', 'extra' => 'another'],
            );
    }

    public async function testAssertRedirectToSignedRouteWithRouteNameToTemporarySignedRoute(
    ): Awaitable<void> {
        $router = $this->router as nonnull;
        $router->get(
            '/test-route',
            async $_ ==> new RedirectResponse(
                ($this->urlGenerator as nonnull)->temporarySignedRoute(
                    $router,
                    'signed-route',
                    60,
                ),
            ),
        );
        (await $this->get('test-route'))
            ->assertRedirectToSignedRoute('signed-route');
    }
}

<<__EntryPoint>>
async function laravel_testing_assert_redirect_to_signed_route_test(
): Awaitable<void> {
    await (new AssertRedirectToSignedRouteTest())->run();
}
