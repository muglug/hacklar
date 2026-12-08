namespace Hacklar\Test\Laravel\Routing;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\{Request, Response};
use type Hacklar\RouteModelBinding;
use type Illuminate\Database\Eloquent\ModelNotFoundException;
use type HH\Lib\Ref;
use type Hacklar\{ControllerActions, Method};
use type Illuminate\Container\Container;
use type Illuminate\Routing\{Controller, Route, Router};
use type Illuminate\Routing\Middleware\SubstituteBindings;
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
 *
 * The matching, OPTIONS and 405 cases follow testMatchesMethodAgainstRequests,
 * testHostMatchesRequests, testRouteSecureMatching,
 * testOptionsResponsesAreGeneratedByDefault and
 * testMethodNotAllowedResponsesAreGeneratedByDefault (405 is a response
 * here, not MethodNotAllowedHttpException); the controller case follows
 * testDispatchingOfControllers with a typed ControllerActions action and
 * constructor middleware; the SubstituteBindings case lists the middleware
 * as Laravel's binding cases do.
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
        $routes = $router->getRoutes()->getRoutes();
        $routes[0]->prefix('prefix');
        self::assertSame('prefix/foo/bar', $routes[0]->uri());

        // Use empty prefix
        $router = new Router();
        $router->get('foo/bar', self::handler());
        $routes = $router->getRoutes()->getRoutes();
        $routes[0]->prefix('/');
        self::assertSame('foo/bar', $routes[0]->uri());

        // Prefix homepage
        $router = new Router();
        $router->get('/', self::handler());
        $routes = $router->getRoutes()->getRoutes();
        $routes[0]->prefix('prefix');
        self::assertSame('prefix', $routes[0]->uri());

        // Prefix homepage with empty prefix
        $router = new Router();
        $router->get('/', self::handler());
        $routes = $router->getRoutes()->getRoutes();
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

    public function testMatchesMethodAgainstRequests(): void {
        $request = Request::create('foo/bar', 'GET');
        $route = new Route(vec[Method::GET], 'foo/{bar}', self::handler());
        self::assertTrue($route->matches($request));

        $route = new Route(vec[Method::POST], 'foo/{bar}', self::handler());
        self::assertFalse($route->matches($request));
        self::assertTrue($route->matches($request, false));

        $route = new Route(vec[Method::GET], 'foo/{bar}', self::handler());
        self::assertContains(Method::HEAD, $route->methods());
    }

    public function testHostMatchesRequests(): void {
        $request = Request::create('http://something.foo.com/foo/bar', 'GET');
        $route = new Route(vec[Method::GET], 'foo/{bar}', self::handler());
        $route->domain('{account}.foo.com');
        self::assertTrue($route->matches($request));

        $request = Request::create('http://something.bar.com/foo/bar', 'GET');
        self::assertFalse($route->matches($request));
    }

    public function testRouteSecureMatching(): void {
        $route = (new Route(vec[Method::GET], 'foo', self::handler()))
            ->requireHttps();
        self::assertTrue(
            $route->matches(Request::create('https://foo.com/foo')),
        );
        self::assertFalse(
            $route->matches(Request::create('http://foo.com/foo')),
        );

        $route = (new Route(vec[Method::GET], 'foo', self::handler()))
            ->requireHttp();
        self::assertFalse(
            $route->matches(Request::create('https://foo.com/foo')),
        );
        self::assertTrue(
            $route->matches(Request::create('http://foo.com/foo')),
        );
    }

    public async function testOptionsResponsesAreGeneratedByDefault(
    ): Awaitable<void> {
        $router = new Router();
        $router->post('foo/bar', self::handler());
        $request = Request::create('foo/bar', 'OPTIONS');
        $response = await $router->dispatch($request);

        self::assertSame(200, $response->status);
        self::assertSame('POST', $response->headers['Allow'] ?? null);
        self::assertSame(vec[Method::OPTIONS], $request->route()?->methods());
    }

    public async function testMethodNotAllowedResponsesAreGeneratedByDefault(
    ): Awaitable<void> {
        $router = new Router();
        $router->post('foo/bar', self::handler());
        $response = await $router->dispatch(Request::create('foo/bar', 'GET'));

        self::assertSame(405, $response->status);
        self::assertSame('POST', $response->headers['Allow'] ?? null);
    }

    public async function testDispatchingOfControllers(): Awaitable<void> {
        $made = new Ref(0);
        $container = new Container();
        $container->bind<RouteTestControllerStub>($_ ==> {
            $made->value++;
            return new RouteTestControllerStub();
        });
        $actions = ControllerActions::forType<RouteTestControllerStub>(
            $container,
            dict[
                'index' => (RouteTestControllerStub $c, Request $r) ==>
                    $c->index($r),
                'show' => (RouteTestControllerStub $c, Request $r) ==>
                    $c->show($r),
            ],
        );
        $router = new Router();
        $router->get('foo/bar', $actions->action('index'));
        $router->get('foo/{id}/show', $actions->action('show'));

        self::assertSame(
            'middleware:index',
            (await $router->dispatch(self::request('foo/bar')))->body,
        );
        // The controller is made once per request, before its middleware.
        self::assertSame(1, $made->value);
        self::assertSame(
            'show:7',
            (await $router->dispatch(self::request('foo/7/show')))->body,
        );
        self::assertSame(2, $made->value);
        self::assertSame(
            nameof RouteTestControllerStub.'@index',
            $router->getRoutes()->getRoutes()[0]->getActionName(),
        );
    }

    public async function testSubstituteBindingsMiddlewareBindsOnce(
    ): Awaitable<void> {
        $router = new Router();
        $calls = new Ref(0);
        $router->bind('bar', async ($value, $_route) ==> {
            $calls->value++;
            return Str\uppercase($value);
        });
        $substitute = new SubstituteBindings($router);
        $router->get('foo/{bar}', self::echoParameter())
            ->middleware($substitute->middleware());

        self::assertSame(
            'TAYLOR',
            (await $router->dispatch(self::request('foo/taylor')))->body,
        );
        self::assertSame(1, $calls->value);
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

final class RouteTestControllerStub extends Controller {
    public function __construct() {
        $this->middleware(
            async (Request $request, \HackCompat\Handler $next) ==> {
                $response = await $next($request);
                return new Response('middleware:'.$response->body, 200);
            },
        )
            ->only('index');
    }

    public function index(Request $_request): Awaitable<Response> {
        return async {
            return new Response('index', 200);
        };
    }

    public function show(Request $request): Awaitable<Response> {
        return async {
            return new Response(
                'show:'.($request->route()?->parameter('id') as string),
                200,
            );
        };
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
