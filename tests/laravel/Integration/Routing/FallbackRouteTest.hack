namespace Hacklar\Test\Laravel\Integration\Routing;

use type Hacklar\HttpError;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Router;

/**
 * Port of laravel/framework tests/Integration/Routing/FallbackRouteTest.php.
 *
 * The Orchestra application is replaced by a router that dispatches the
 * request directly; an unmatched request is the router's 404 HttpError,
 * which the application's exception handler renders as Not Found. The
 * '{any}' wildcard with where('any', '.*') matches one segment, which is
 * all the case requests.
 *
 * Left out: testRespondWithNamedFallbackRoute (Router::respondWithRoute()
 * is not ported).
 */
final class FallbackRouteTest extends TestCase {
    public async function testBasicFallback(): Awaitable<void> {
        $router = new Router();
        $router->fallback(async $_ ==> new Response('fallback', 404));
        $router->get('one', async $_ ==> new Response('one', 200));

        self::assertStringContainsString(
            'one',
            (await self::get($router, '/one'))->body,
        );
        self::assertStringContainsString(
            'fallback',
            (await self::get($router, '/non-existing'))->body,
        );
        self::assertSame(
            404,
            (await self::get($router, '/non-existing'))->status,
        );
    }

    public async function testFallbackWithPrefix(): Awaitable<void> {
        $router = new Router();
        $router->group(
            shape('prefix' => 'prefix'),
            $group ==> {
                $group->fallback(async $_ ==> new Response('fallback', 404));
                $group->get('one', async $_ ==> new Response('one', 200));
            },
        );

        self::assertStringContainsString(
            'one',
            (await self::get($router, '/prefix/one'))->body,
        );
        self::assertStringContainsString(
            'fallback',
            (await self::get($router, '/prefix/non-existing'))->body,
        );
        self::assertStringContainsString(
            'fallback',
            (
                await self::get(
                    $router,
                    '/prefix/non-existing/with/multiple/segments',
                )
            )->body,
        );
        try {
            await self::get($router, '/non-existing');
            self::fail('Expected a 404 HttpError.');
        } catch (HttpError $e) {
            self::assertSame(404, $e->status);
        }
    }

    public async function testFallbackWithWildcards(): Awaitable<void> {
        $router = new Router();
        $router->fallback(async $_ ==> new Response('fallback', 404));
        $router->get('one', async $_ ==> new Response('one', 200));
        $router->get('{any}', async $_ ==> new Response('wildcard', 200))
            ->where(dict['any' => $_ ==> true]);

        self::assertStringContainsString(
            'one',
            (await self::get($router, '/one'))->body,
        );
        $request = new Request('GET', '/non-existing');
        $response = await $router->dispatch($request);
        self::assertStringContainsString('wildcard', $response->body);
        self::assertSame(200, $response->status);
        self::assertSame('non-existing', $request->route()?->parameter('any'));
    }

    public async function testNoRoutes(): Awaitable<void> {
        $router = new Router();
        $router->fallback(async $_ ==> new Response('fallback', 404));

        self::assertStringContainsString(
            'fallback',
            (await self::get($router, '/non-existing'))->body,
        );
        self::assertSame(
            404,
            (await self::get($router, '/non-existing'))->status,
        );
    }

    public async function testNoFallbacks(): Awaitable<void> {
        $router = new Router();
        $router->get('one', async $_ ==> new Response('one', 200));

        self::assertStringContainsString(
            'one',
            (await self::get($router, '/one'))->body,
        );
        self::assertSame(200, (await self::get($router, '/one'))->status);
    }

    private static function get(
        Router $router,
        string $path,
    ): Awaitable<Response> {
        return $router->dispatch(new Request('GET', $path));
    }
}

<<__EntryPoint>>
async function laravel_integration_routing_fallback_route_test(
): Awaitable<void> {
    await (new FallbackRouteTest())->run();
}
