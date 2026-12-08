namespace Hacklar\Test\Laravel\Routing;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\{Request, Response};
use type Hacklar\RouteModelBinding;
use type Illuminate\Database\Eloquent\ModelNotFoundException;
use type HH\Lib\Ref;
use type Hacklar\{ControllerActions, Method};
use type Illuminate\Container\Container;
use type Illuminate\Routing\{
    Controller,
    ResourceActions,
    ResourceRegistrar,
    Route,
    Router,
};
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
 *
 * The resource cases (testShallowResourceRouting, testResourceRouting,
 * testResourceRoutingParameters) pass typed actions rather than a
 * controller name; URIs carry a leading slash, and wildcards are the
 * singular name only after singularParameters(), which Laravel turns on by
 * default (the default wildcard here is 'id'). The PendingResource
 * parameter()/parameters('singular') forms are left out. The QUERY,
 * uses(), input(), toResponse(), withTrashed and
 * substituteImplicitBindingsUsing cases follow testQueryRoutesAreDispatched,
 * testCurrentRouteUses and the router methods they name.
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

    // Laravel's Router forwards the where* helpers to a RouteRegistrar,
    // whose group applies them to its routes.
    public async function testWhereHelpersApplyToGroupedRoutes(
    ): Awaitable<void> {
        $router = new Router();
        $router->whereNumber('bar')
            ->group($router ==> {
                $router->get('foo/{bar}', self::echoParameter());
            });
        self::assertSame(
            '5',
            (await $router->dispatch(self::request('foo/5')))->body,
        );
        $failure = null;
        try {
            await $router->dispatch(self::request('foo/taylor'));
        } catch (\Hacklar\HttpError $e) {
            $failure = $e->status;
        }
        self::assertSame(404, $failure);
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

    public function testShallowResourceRouting(): void {
        ResourceRegistrar::singularParameters();
        try {
            $router = new Router();
            $router->resource(
                'foo.bar',
                null,
                self::resourceActions(),
                shape('shallow' => true),
            );
            $routes = $router->getRoutes()->getRoutes();

            self::assertSame('/foo/{foo}/bar', $routes[0]->uri());
            self::assertSame('/foo/{foo}/bar/create', $routes[1]->uri());
            self::assertSame('/foo/{foo}/bar', $routes[2]->uri());
            self::assertSame('/bar/{bar}', $routes[3]->uri());
            self::assertSame('/bar/{bar}/edit', $routes[4]->uri());
            self::assertSame('/bar/{bar}', $routes[5]->uri());
            self::assertSame('/bar/{bar}', $routes[6]->uri());

            $router = new Router();
            $router->resource('foo', null, self::resourceActions());
            $router->resource(
                'foo.bar.baz',
                null,
                self::resourceActions(),
                shape('shallow' => true),
            );
            $routes = $router->getRoutes()->getRoutes();
            self::assertSame('/foo', $routes[0]->uri());
            self::assertSame('/foo/{foo}', $routes[3]->uri());
            self::assertSame('/foo/{foo}/bar/{bar}/baz', $routes[7]->uri());
            self::assertSame(
                '/foo/{foo}/bar/{bar}/baz/create',
                $routes[8]->uri(),
            );
            self::assertSame('/baz/{baz}', $routes[10]->uri());
        } finally {
            ResourceRegistrar::singularParameters(false);
        }
    }

    public function testResourceRouting(): void {
        $router = new Router();
        $router->resource('foo', null, self::resourceActions());
        self::assertCount(7, $router->getRoutes()->getRoutes());

        $router = new Router();
        $router->resource(
            'foo',
            null,
            self::resourceActions(),
            shape('only' => vec['update']),
        );
        self::assertCount(1, $router->getRoutes()->getRoutes());

        $router = new Router();
        $router->resource(
            'foo',
            null,
            self::resourceActions(),
            shape('only' => vec['show', 'destroy']),
        );
        self::assertCount(2, $router->getRoutes()->getRoutes());

        $router = new Router();
        $router->resource(
            'foo',
            null,
            self::resourceActions(),
            shape('except' => vec['show', 'destroy']),
        );
        self::assertCount(5, $router->getRoutes()->getRoutes());

        ResourceRegistrar::singularParameters();
        try {
            $router = new Router();
            $router->resource(
                'foo-bars',
                null,
                self::resourceActions(),
                shape('only' => vec['show']),
            );
            self::assertSame(
                '/foo-bars/{foo_bar}',
                $router->getRoutes()->getRoutes()[0]->uri(),
            );

            $router = new Router();
            $router->resource(
                'foo-bar.foo-baz',
                null,
                self::resourceActions(),
                shape('only' => vec['show']),
            );
            self::assertSame(
                '/foo-bar/{foo_bar}/foo-baz/{foo_baz}',
                $router->getRoutes()->getRoutes()[0]->uri(),
            );

            $router = new Router();
            $router->resource(
                'foo-bars',
                null,
                self::resourceActions(),
                shape('only' => vec['show'], 'as' => 'prefix'),
            );
            $routes = $router->getRoutes()->getRoutes();
            self::assertSame('/foo-bars/{foo_bar}', $routes[0]->uri());
            self::assertSame('prefix.foo-bars.show', $routes[0]->getName());
        } finally {
            ResourceRegistrar::singularParameters(false);
        }

        $verbs = ResourceRegistrar::verbs();
        ResourceRegistrar::verbs(
            dict['create' => 'ajouter', 'edit' => 'modifier'],
        );
        try {
            $router = new Router();
            $router->resource('foo', null, self::resourceActions());
            $routes = $router->getRoutes();
            self::assertSame(
                '/foo/ajouter',
                $routes->getByName('foo.create')?->uri(),
            );
            self::assertSame(
                '/foo/{id}/modifier',
                $routes->getByName('foo.edit')?->uri(),
            );
        } finally {
            ResourceRegistrar::verbs($verbs);
        }
    }

    public function testResourceRoutingParameters(): void {
        ResourceRegistrar::singularParameters();
        try {
            $router = new Router();
            $router->resource('foos', null, self::resourceActions());
            $router->resource('foos.bars', null, self::resourceActions());
            $routes = $router->getRoutes()->getRoutes();
            self::assertSame('/foos/{foo}', $routes[3]->uri());
            self::assertSame('/foos/{foo}/bars/{bar}', $routes[10]->uri());

            ResourceRegistrar::setParameters(
                dict['foos' => 'oof', 'bazs' => 'b'],
            );
            $router = new Router();
            $router->resource('bars.foos.bazs', null, self::resourceActions());
            self::assertSame(
                '/bars/{bar}/foos/{oof}/bazs/{b}',
                $router->getRoutes()->getRoutes()[3]->uri(),
            );
        } finally {
            ResourceRegistrar::setParameters();
            ResourceRegistrar::singularParameters(false);
        }

        $router = new Router();
        $router->resource(
            'foos.bars',
            null,
            self::resourceActions(),
            shape('parameters' => dict['foos' => 'foo', 'bars' => 'bar']),
        );
        self::assertSame(
            '/foos/{foo}/bars/{bar}',
            $router->getRoutes()->getRoutes()[3]->uri(),
        );
    }

    public function testSoftDeletableResourcesAllowTrashedBindings(): void {
        $router = new Router();
        $router->softDeletableResources(dict['foo' => self::resourceActions()]);
        foreach ($router->getRoutes()->getRoutes() as $route)
            self::assertTrue($route->allowsTrashedBindings());
        $route = $router->get('bar', self::handler());
        self::assertFalse($route->allowsTrashedBindings());
        self::assertTrue($route->withTrashed()->allowsTrashedBindings());
        self::assertFalse($route->withTrashed(false)->allowsTrashedBindings());
    }

    public async function testQueryRoutesAreDispatched(): Awaitable<void> {
        $router = new Router();
        $router->query(
            'products/search',
            async $_request ==> new Response(
                $router->getCurrentRequest()?->query('name') as string,
                200,
            ),
        );

        $request = new Request(
            'QUERY',
            '/products/search',
            '',
            dict[],
            dict[],
            dict['name' => 'taylor'],
        );
        self::assertSame('taylor', (await $router->dispatch($request))->body);
        self::assertEquals(
            vec[Method::QUERY],
            $router->getRoutes()->getRoutes()[0]->methods(),
        );
    }

    public async function testAnyRoutesRespondToQueryRequests(
    ): Awaitable<void> {
        $router = new Router();
        $router->any('foo', self::handler());
        self::assertSame(
            'hello',
            (await $router->dispatch(new Request('QUERY', '/foo')))->body,
        );
    }

    public async function testCurrentRouteUses(): Awaitable<void> {
        $container = new Container();
        $container->bind<RouteTestControllerStub>(
            $_ ==> new RouteTestControllerStub(),
        );
        $actions = ControllerActions::forType<RouteTestControllerStub>(
            $container,
            dict[
                'index' => (RouteTestControllerStub $c, Request $r) ==>
                    $c->index($r),
            ],
        );
        $router = new Router();
        $router->get('foo/bar', $actions->action('index'))->name('foo.bar');
        self::assertNull($router->currentRouteAction());

        await $router->dispatch(self::request('foo/bar'));
        self::assertTrue($router->uses('*RouteTestControllerStub*'));
        self::assertTrue($router->uses('*RouteTestControllerStub@index'));
        self::assertTrue(
            $router->uses('*RouteTestControllerStub*', '*FooController*'),
        );
        self::assertFalse($router->uses('*BarController*', '*FooController*'));
        self::assertTrue(
            $router->currentRouteUses(nameof RouteTestControllerStub.'@index'),
        );
    }

    public async function testInputReadsTheCurrentRouteParameter(
    ): Awaitable<void> {
        $router = new Router();
        $router->get(
            'foo/{bar}',
            async $_ ==> new Response(
                ($router->input('bar') as string).
                ':'.
                ($router->input('baz', 'none') as string),
                200,
            ),
        );
        self::assertSame(
            'taylor:none',
            (await $router->dispatch(self::request('foo/taylor')))->body,
        );
    }

    public async function testRespondWithRouteRunsTheNamedRoute(
    ): Awaitable<void> {
        $router = new Router();
        $router->get('target', async $_ ==> new Response('target', 200))
            ->name('target');
        $router->get(
            'source',
            async $_ ==> await $router->respondWithRoute('target'),
        );
        self::assertSame(
            'target',
            (await $router->dispatch(self::request('source')))->body,
        );
        self::assertSame(
            'target',
            (await $router->dispatchToRoute(self::request('target')))->body,
        );
    }

    public function testToResponse(): void {
        $request = self::request('foo');
        $response = Router::toResponse($request, 'hello');
        self::assertSame('hello', $response->body);
        self::assertSame(
            'text/html',
            $response->headers['Content-Type'] ?? null,
        );
        $json = Router::toResponse($request, dict['a' => 1]);
        self::assertSame('{"a":1}', $json->body);
        $kept = new Response('kept', 201);
        self::assertSame($kept, Router::toResponse($request, $kept));
    }

    public async function testSubstituteImplicitBindingsUsing(
    ): Awaitable<void> {
        $router = new Router();
        $calls = new Ref(0);
        $router->substituteImplicitBindingsUsing(
            async ($_container, $route, $default) ==> {
                $calls->value++;
                await $default();
                $route->setParameter('bar', 'replaced');
            },
        );
        $router->get('foo/{bar}', self::echoParameter())
            ->middleware((new SubstituteBindings($router))->middleware());
        self::assertSame(
            'replaced',
            (await $router->dispatch(self::request('foo/taylor')))->body,
        );
        self::assertSame(1, $calls->value);
    }

    private static function resourceActions(): ResourceActions {
        return shape(
            'index' => self::handler(),
            'create' => self::handler(),
            'store' => self::handler(),
            'show' => self::handler(),
            'edit' => self::handler(),
            'update' => self::handler(),
            'destroy' => self::handler(),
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
