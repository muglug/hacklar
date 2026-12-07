namespace Hacklar\Test\Laravel\Routing;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\{Request, Response};
use type Hacklar\RouteModelBinding;
use type Illuminate\Database\Eloquent\ModelNotFoundException;
use type Illuminate\Routing\{Route, Router};
use namespace HH\Lib\Str;

/**
 * Port of cases from laravel/framework tests/Routing/RoutingRouteTest.php.
 *
 * Only the cases that check route URIs and explicit bindings are ported so
 * far; the rest of the file needs controller strings, the container and
 * other routing features that are reshaped here. Routes are built from a
 * method enum and a handler, and getRoutes() returns them as a list.
 *
 * Bindings run when the route runs, so no SubstituteBindings middleware is
 * listed. Binders are closures rather than 'Class@method' strings, and
 * model() takes the model's RouteModelBinding instead of a class whose
 * where()->first() the container resolves; the stub models wrap the
 * value their PHP counterparts return from first().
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

    public async function testRouteBinding(): Awaitable<void> {
        $router = new Router();
        $router->get('foo/{bar}', self::echoParameter());
        $router->bind('bar', async ($value, $_route) ==> Str\uppercase($value));
        self::assertSame(
            'TAYLOR',
            (await $router->dispatch(self::request('foo/taylor')))->body,
        );
    }

    public async function testModelBinding(): Awaitable<void> {
        $router = new Router();
        $router->get('foo/{bar}', self::echoParameter());
        $router->model('bar', RouteModelBindingStub::binding());
        self::assertSame(
            'TAYLOR',
            (await $router->dispatch(self::request('foo/taylor')))->body,
        );
    }

    public async function testModelBindingWithNullReturn(): Awaitable<void> {
        $router = new Router();
        $router->get('foo/{bar}', self::echoParameter());
        $router->model('bar', RouteModelBindingNullStub::binding());

        try {
            await $router->dispatch(self::request('foo/taylor'));
            self::fail('Expected a ModelNotFoundException.');
        } catch (ModelNotFoundException $e) {
            self::assertSame(
                'No query results for model ['.
                nameof RouteModelBindingNullStub.
                '].',
                $e->getMessage(),
            );
        }
    }

    public async function testModelBindingWithCustomNullReturn(
    ): Awaitable<void> {
        $router = new Router();
        $router->get('foo/{bar}', self::echoParameter());
        $router->model(
            'bar',
            RouteModelBindingNullStub::binding(),
            async $_ ==> 'missing',
        );
        self::assertSame(
            'missing',
            (await $router->dispatch(self::request('foo/taylor')))->body,
        );
    }

    public async function testModelBindingWithBindingClosure(
    ): Awaitable<void> {
        $router = new Router();
        $router->get('foo/{bar}', self::echoParameter());
        $router->model(
            'bar',
            RouteModelBindingNullStub::binding(),
            async $value ==> Str\lowercase($value).'alt',
        );
        self::assertSame(
            'tayloralt',
            (await $router->dispatch(self::request('foo/TAYLOR')))->body,
        );
    }

    public async function testRoutePreservingOriginalParametersState(
    ): Awaitable<void> {
        $router = new Router();
        $router->bind('bar', async ($value, $_route) ==> Str\length($value));
        $router->get('foo/{bar}', async $_ ==> {
            $route = $router->getCurrentRoute();
            invariant($route is nonnull, 'Expected a current route.');

            self::assertSame('taylor', $route->originalParameter('bar'));
            self::assertSame(
                'default',
                $route->originalParameter('unexisting', 'default'),
            );
            self::assertEquals(
                dict['bar' => 'taylor'],
                $route->originalParameters(),
            );

            return new Response((string)$route->parameter('bar'), 200);
        });

        self::assertSame(
            '6',
            (await $router->dispatch(self::request('foo/taylor')))->body,
        );
    }

    private static function request(string $path): Request {
        return new Request('GET', '/'.$path);
    }

    // Laravel's function ($bar) { return $bar; }: the bound parameter,
    // written out as the response body.
    private static function echoParameter(): (function(
        Request,
    ): Awaitable<Response>) {
        return async (Request $request): Awaitable<Response> ==> {
            $value = $request->route()?->parameter('bar');
            return new Response(
                $value is RouteModelBindingStub
                    ? $value->value
                    : $value as string,
                200,
            );
        };
    }

    private static function handler(): (function(
        Request,
    ): Awaitable<Response>) {
        return async $_ ==> new Response('hello', 200);
    }
}

final class RouteModelBindingStub {
    public function __construct(public string $value) {}

    public static function binding(): RouteModelBinding {
        return RouteModelBinding::forModel<RouteModelBindingStub>(
            async ($value, $_field) ==>
                new RouteModelBindingStub(Str\uppercase($value)),
        );
    }
}

final class RouteModelBindingNullStub {
    public static function binding(): RouteModelBinding {
        return RouteModelBinding::forModel<RouteModelBindingNullStub>(
            async ($_value, $_field) ==> null,
        );
    }
}

<<__EntryPoint>>
async function laravel_routing_route_test(): Awaitable<void> {
    await (new RoutingRouteTest())->run();
}
