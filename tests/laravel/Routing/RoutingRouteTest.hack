namespace Hacklar\Test\Laravel\Routing;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\{Route, Router};

/**
 * Port of cases from laravel/framework tests/Routing/RoutingRouteTest.php.
 *
 * Only the cases that check route URIs are ported so far; the rest of the
 * file needs controller strings, the container, implicit bindings and
 * other routing features that are reshaped here. Routes are built from a
 * method enum and a handler, and getRoutes() returns them as a list.
 */
final class RoutingRouteTest extends TestCase {
    public function testRoutePrefixParameterParsing(): void {
        $route = new Route(vec[\Hacklar\Method::GET], '/foo', self::handler());
        $route->prefix('profiles/{user:username}/portfolios');

        self::assertSame('profiles/{user}/portfolios/foo', $route->uri());
        self::assertSame('username', $route->bindingFieldFor('user'));
    }

    public function testRoutePrefixing(): void {
        // Prefix route
        $router = new Router();
        $router->get('foo/bar', self::handler());
        $routes = $router->getRoutes();
        $routes[0]->prefix('prefix');
        self::assertSame('prefix/foo/bar', $routes[0]->uri());

        // Use empty prefix
        $router = new Router();
        $router->get('foo/bar', self::handler());
        $routes = $router->getRoutes();
        $routes[0]->prefix('/');
        self::assertSame('foo/bar', $routes[0]->uri());

        // Prefix homepage
        $router = new Router();
        $router->get('/', self::handler());
        $routes = $router->getRoutes();
        $routes[0]->prefix('prefix');
        self::assertSame('prefix', $routes[0]->uri());

        // Prefix homepage with empty prefix
        $router = new Router();
        $router->get('/', self::handler());
        $routes = $router->getRoutes();
        $routes[0]->prefix('/');
        self::assertSame('/', $routes[0]->uri());
    }

    public function testRouteDomainSetter(): void {
        $route =
            new Route(vec[\Hacklar\Method::GET], 'foo/bar', self::handler());
        self::assertNull($route->getDomain());

        $route->domain('api.foo.bar');
        self::assertSame('api.foo.bar', $route->getDomain());
    }

    public function testSetUri(): void {
        $route = new Route(vec[\Hacklar\Method::GET], 'foo', self::handler());
        $route->setUri('posts/{post:slug}');

        self::assertSame('posts/{post}', $route->uri());
        self::assertSame('slug', $route->bindingFieldFor('post'));
    }

    private static function handler(): (function(
        Request,
    ): Awaitable<Response>) {
        return async $_ ==> new Response(200, 'hello');
    }
}

<<__EntryPoint>>
async function laravel_routing_route_test(): Awaitable<void> {
    await (new RoutingRouteTest())->run();
}
