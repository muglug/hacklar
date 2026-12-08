namespace Hacklar\Test\Laravel\Integration\Routing;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Http\Response;
use type Illuminate\Routing\UrlGenerator;

enum SimpleRouteTestRouteName: string as string {
    UserIndex = 'users.index';
}

/**
 * Port of laravel/framework tests/Integration/Routing/SimpleRouteTest.php.
 *
 * Routes are registered on the application's router, and handlers return
 * responses. The string-backed enum route name is a Hack enum declared
 * `as string`, and route() is the URL generator's route() given the
 * router.
 */
final class SimpleRouteTest extends ApplicationTestCase {
    public async function testSimpleRouteThroughTheFramework(
    ): Awaitable<void> {
        $this->app
            ->router()
            ->get('/', async $_ ==> new Response('Hello World'));

        $response = await $this->get('/');

        self::assertSame('Hello World', $response->content());

        $response = await $this->get('/?foo=bar');

        self::assertSame('Hello World', $response->content());

        self::assertSame('bar', $response->baseRequest?->query('foo'));
    }

    public async function testSimpleRouteWitStringBackedEnumRouteNameThroughTheFramework(
    ): Awaitable<void> {
        $router = $this->app->router();
        $router->get('/', async $_ ==> new Response('Hello World'))
            ->name(SimpleRouteTestRouteName::UserIndex);

        $response = await $this->get(
            $this->app
                ->get<UrlGenerator>()
                ->route(
                    $router,
                    SimpleRouteTestRouteName::UserIndex,
                    dict['foo' => 'bar'],
                ),
        );

        self::assertSame('Hello World', $response->content());

        self::assertSame('bar', $response->baseRequest?->query('foo'));
    }
}

<<__EntryPoint>>
async function laravel_integration_routing_simple_route_test(
): Awaitable<void> {
    await (new SimpleRouteTest())->run();
}
