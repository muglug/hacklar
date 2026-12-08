namespace Hacklar\Test\Laravel\Testing;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Http\{RedirectResponse, Response};
use type Illuminate\Routing\{Router, UrlGenerator};

/**
 * Port of laravel/framework tests/Testing/AssertRedirectToRouteTest.php.
 *
 * Hack differences:
 * - The application is ApplicationTestCase's rather than Testbench's.
 *   Routes are registered on its router with their leading slash, and
 *   the URL generator takes the router to resolve route names.
 * - A positional route parameter ('hello') is given by name, as route
 *   parameters are dict<string, string>.
 * - There are no facades to reset in tearDown.
 */
final class AssertRedirectToRouteTest extends ApplicationTestCase {
    private ?Router $router = null;
    private ?UrlGenerator $urlGenerator = null;

    <<__Override>>
    protected function setUp(): void {
        $router = $this->app->router();
        $this->router = $router;
        $ok = async $_ ==> new Response('ok');
        $router->get('/named-route', $ok)->name('named-route');
        $router->get('/named-route-with-param/{param}', $ok)
            ->name('named-route-with-param');
        $router->get('/', $ok)->name('route-with-empty-uri');
        $this->urlGenerator = $this->app->get<UrlGenerator>();
    }

    private function redirectTo(
        string $name,
        dict<string, string> $parameters = dict[],
    ): RedirectResponse {
        return new RedirectResponse(
            ($this->urlGenerator as nonnull)
                ->route($this->router as nonnull, $name, $parameters),
        );
    }

    public async function testAssertRedirectToRouteWithRouteName(
    ): Awaitable<void> {
        ($this->router as nonnull)->get(
            '/test-route',
            async $_ ==> $this->redirectTo('named-route'),
        );
        (await $this->get('test-route'))->assertRedirectToRoute('named-route');
    }

    public async function testAssertRedirectToRouteWithRouteNameAndParams(
    ): Awaitable<void> {
        $router = $this->router as nonnull;
        $router->get(
            '/test-route',
            async $_ ==> $this->redirectTo(
                'named-route-with-param',
                dict['param' => 'hello'],
            ),
        );
        $router->get(
            '/test-route-with-extra-param',
            async $_ ==> $this->redirectTo(
                'named-route-with-param',
                dict['param' => 'foo', 'extra' => 'another'],
            ),
        );
        (await $this->get('test-route'))->assertRedirectToRoute(
            'named-route-with-param',
            dict['param' => 'hello'],
        );
        (await $this->get('test-route-with-extra-param'))
            ->assertRedirectToRoute(
                'named-route-with-param',
                dict['param' => 'foo', 'extra' => 'another'],
            );
    }

    public async function testAssertRedirectToRouteWithRouteNameAndParamsWhenRouteUriIsEmpty(
    ): Awaitable<void> {
        ($this->router as nonnull)->get(
            '/test-route',
            async $_ ==>
                $this->redirectTo('route-with-empty-uri', dict['foo' => 'bar']),
        );
        (await $this->get('test-route'))
            ->assertRedirectToRoute(
                'route-with-empty-uri',
                dict['foo' => 'bar'],
            );
    }
}

<<__EntryPoint>>
async function laravel_testing_assert_redirect_to_route_test(
): Awaitable<void> {
    await (new AssertRedirectToRouteTest())->run();
}
