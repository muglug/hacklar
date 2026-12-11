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
use namespace HH\Lib\{Str, Vec};

/**
 * Port of cases from laravel/framework tests/Routing/RoutingRouteTest.php.
 *
 * Routes are built from a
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
 *
 * Closures read route parameters from the route (with PHP's defaults
 * written in), middleware aliases name closures and take no ":param"
 * suffix, and a route's 'domain' action key is a group domain.
 *
 * Left out:
 * - Controller strings, 'Class@method' actions, invokable classes, the
 *   'namespace' group key and route files: testControllerClosureMiddleware,
 *   testFluentRouting, testFluentRoutingWithControllerAction,
 *   testControllerCallActionMethodParameters, testRouteClassBinding,
 *   testRouteClassMethodBinding, testRouteGroupingOutsideOfInheritedNamespace,
 *   testRouteGroupingFromFile, testMergingControllerUses,
 *   testInvalidActionException, testControllerRouting,
 *   testControllerRoutingArrayCallable, testCallableControllerRouting,
 *   testControllerMiddlewareGroups, testDispatchingCallableActionClasses,
 *   testRouteFlushController, testMiddlewareCanBeSkippedFromResources,
 *   testResourceRouteNaming, testRouteMiddlewareMergeWithMiddlewareAttributesAsStrings.
 * - The action array and macros (no runtime magic): testRouteGetAction,
 *   testMacro, testRouteMacro, testRouteCanMiddlewareCanBeAssigned (no
 *   'can:' string middleware), testRouteDeserializationAllowedClasses
 *   (no route serialization).
 * - Container injection of closure parameters by reflection and
 *   contextual attributes: testClassesCanBeInjectedIntoRoutes,
 *   testNullValuesCanBeInjectedIntoRoutes, testModelBindingThroughIOC,
 *   testImplicitBindingThroughIOC,
 *   testRouteDependenciesCanBeResolvedThroughAttributes,
 *   testAfterResolvingAttributeCallbackIsCalledOnRouteDependenciesResolution.
 * - Implicit binding by parameter type hints (bindings are declared with
 *   RouteModelBinding and are covered in the binding tests):
 *   testModelBindingWithCompoundParameterName,
 *   testModelBindingWithCompoundParameterNameAndRouteBinding,
 *   testImplicitBindings, testImplicitBindingsWithClosure,
 *   testImplicitBindingsWhereScopedBindingsArePrevented,
 *   testParentChildImplicitBindings,
 *   testParentChildImplicitBindingsWhereOnlySomeParametersAreScoped,
 *   testApiResourceScopingWhenChildDoesNotBelongToParent,
 *   testParentChildImplicitBindingsProperlyCamelCased,
 *   testImplicitBindingsWithOptionalParameterWithExistingKeyInUri,
 *   testOptionalBackedEnumsReturnNullWhenMissing,
 *   testImplicitBindingsWithMissingModelHandledByMissing,
 *   testImplicitBindingsWithMissingModelHandledByMissingOnGroupLevel,
 *   testImplicitBindingsWithOptionalParameterWithNoKeyInUri,
 *   testImplicitBindingsWithOptionalParameterUsingEnumIsAlwaysCastedToEnum,
 *   testImplicitBindingsWithOptionalParameterWithNonExistingKeyInUri,
 *   testTeams.
 * - Middleware classes resolved by name, Responsable middleware returns
 *   and priority by class name: testReturnsResponseWhenMiddlewareReturnsResponsable,
 *   testRedirectResponseCanBeReturnedAsResponsable,
 *   testMiddlewarePrioritySorting.
 * - Mocked event dispatchers and Symfony's ETag handling:
 *   testRouterFiresRoutedEvent, testRouterFiresRouteMatchingEvent,
 *   testItDispatchesEventsWhilePreparingRequest,
 *   testNotModifiedResponseIsProperlyReturned.
 * - A fluent prefix() inside a group is a nested group here, so it
 *   follows the group's prefix rather than coming first as Laravel's
 *   route-action merge puts it: the "layer skipped" half of
 *   testNestedRouteGroupingWithAs, and testNestedRouteGroupingPrefixing.
 * - The redirect destination is filled from route parameters directly, so
 *   a missing one stays in place rather than raising
 *   UrlGenerationException: testRouteRedirectExceptionWhenMissingExpectedParameters.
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

    // A route handler that writes $body as the response.
    private static function says(string $body): (function(
        Request,
    ): Awaitable<Response>) {
        return async $_ ==> new Response($body, 200);
    }

    // The response body of dispatching $request.
    private static async function body(
        Router $router,
        Request $request,
    ): Awaitable<string> {
        return (await $router->dispatch($request))->body;
    }

    // Laravel's closures take route parameters as arguments with PHP
    // defaults; here the handler reads them from the route with the same
    // defaults.
    public async function testBasicDispatchingOfRoutes(): Awaitable<void> {
        $router = new Router();
        $router->get('foo/bar', self::says('hello'));
        self::assertSame(
            'hello',
            await self::body($router, Request::create('foo/bar', 'GET')),
        );

        $router = new Router();
        $router->get('foo/bar', async $_ ==> {
            throw new \Illuminate\Http\Exceptions\HttpResponseException(
                new Response('hello', 200),
            );
        });
        self::assertSame(
            'hello',
            await self::body($router, Request::create('foo/bar', 'GET')),
        );

        $param = (Request $request, string $name, ?string $default = null) ==>
            (string)($request->route()?->parameter($name) ?? $default);

        // Laravel's 'domain' action key is a group domain here; a fluent
        // domain() comes after the route is keyed in the collection.
        $router = new Router();
        $router->group(
            shape('domain' => 'api.{name}.bar'),
            $router ==> {
                $router->get(
                    'foo/bar',
                    async $r ==> new Response($param($r, 'name'), 200),
                );
            },
        );
        $router->group(
            shape('domain' => 'api.{name}.baz'),
            $router ==> {
                $router->get(
                    'foo/bar',
                    async $r ==> new Response($param($r, 'name'), 200),
                );
            },
        );
        self::assertSame(
            'taylor',
            await self::body(
                $router,
                Request::create('http://api.taylor.bar/foo/bar', 'GET'),
            ),
        );
        self::assertSame(
            'dayle',
            await self::body(
                $router,
                Request::create('http://api.dayle.baz/foo/bar', 'GET'),
            ),
        );

        $router = new Router();
        $router->get(
            'foo/{age}',
            async $r ==>
                new Response($param($r, 'name').$param($r, 'age'), 200),
        )
            ->domain('api.{name}.bar');
        self::assertSame(
            'taylor25',
            await self::body(
                $router,
                Request::create('http://api.taylor.bar/foo/25', 'GET'),
            ),
        );

        $router = new Router();
        $router->get('foo/bar', self::says('hello'));
        $router->post('foo/bar', self::says('post hello'));
        self::assertSame(
            'hello',
            await self::body($router, Request::create('foo/bar', 'GET')),
        );
        self::assertSame(
            'post hello',
            await self::body($router, Request::create('foo/bar', 'POST')),
        );

        $router = new Router();
        $router->get(
            'foo/{bar}',
            async $r ==> new Response($param($r, 'bar'), 200),
        );
        self::assertSame(
            'taylor',
            await self::body($router, Request::create('foo/taylor', 'GET')),
        );

        $router = new Router();
        $router->get(
            'foo/{bar}/{baz?}',
            async $r ==>
                new Response($param($r, 'bar').$param($r, 'baz', '25'), 200),
        );
        self::assertSame(
            'taylor25',
            await self::body($router, Request::create('foo/taylor', 'GET')),
        );

        $router = new Router();
        $router->get(
            'foo/{name}/boom/{age?}/{location?}',
            async $r ==> new Response(
                $param($r, 'name').
                $param($r, 'age', '25').
                $param($r, 'location', 'AR'),
                200,
            ),
        );
        self::assertSame(
            'taylor30AR',
            await self::body(
                $router,
                Request::create('foo/taylor/boom/30', 'GET'),
            ),
        );

        $router = new Router();
        $router->get(
            '{bar}/{baz?}',
            async $r ==>
                new Response($param($r, 'bar').$param($r, 'baz', '25'), 200),
        );
        self::assertSame(
            'taylor25',
            await self::body($router, Request::create('taylor', 'GET')),
        );

        $router = new Router();
        $router->get(
            '{baz?}',
            async $r ==> new Response($param($r, 'baz', '25'), 200),
        );
        self::assertSame(
            '25',
            await self::body($router, Request::create('/', 'GET')),
        );
        self::assertSame(
            '30',
            await self::body($router, Request::create('30', 'GET')),
        );

        $router = new Router();
        $router->get(
            '{foo?}/{baz?}',
            async $r ==> new Response(
                $param($r, 'foo', 'taylor').$param($r, 'baz', '25'),
                200,
            ),
        )
            ->name('foo');
        self::assertSame(
            'taylor25',
            await self::body($router, Request::create('/', 'GET')),
        );
        self::assertSame(
            'fred25',
            await self::body($router, Request::create('fred', 'GET')),
        );
        self::assertSame(
            'fred30',
            await self::body($router, Request::create('fred/30', 'GET')),
        );
        self::assertTrue($router->currentRouteNamed('foo'));
        self::assertTrue($router->currentRouteNamed('fo*'));
        self::assertTrue($router->is('foo'));
        self::assertTrue($router->is('foo', 'bar'));
        self::assertFalse($router->is('bar'));

        $router = new Router();
        $router->get(
            'foo/{file}',
            async $r ==> new Response($param($r, 'file'), 200),
        );
        self::assertSame(
            'oxygen%20',
            await self::body(
                $router,
                Request::create('http://test.com/foo/oxygen%2520', 'GET'),
            ),
        );

        $router = new Router();
        $router->patch('foo/bar', self::says('bar'))->name('foo');
        self::assertSame(
            'bar',
            await self::body($router, Request::create('foo/bar', 'PATCH')),
        );
        self::assertSame('foo', $router->currentRouteName());

        $router = new Router();
        $router->get('foo/bar', self::says('hello'));
        self::assertEmpty(
            await self::body($router, Request::create('foo/bar', 'HEAD')),
        );

        $router = new Router();
        $router->any('foo/bar', self::says('hello'));
        self::assertEmpty(
            await self::body($router, Request::create('foo/bar', 'HEAD')),
        );

        $router = new Router();
        $router->get('foo/bar', self::says('first'));
        $router->get('foo/bar', self::says('second'));
        self::assertSame(
            'second',
            await self::body($router, Request::create('foo/bar', 'GET')),
        );

        $router = new Router();
        $router->get('foo/bar/åαф', self::says('hello'));
        self::assertSame(
            'hello',
            await self::body(
                $router,
                Request::create('foo/bar/%C3%A5%CE%B1%D1%84', 'GET'),
            ),
        );
    }

    public async function testClosureMiddleware(): Awaitable<void> {
        $router = new Router();
        $router->get('foo/bar', self::says('hello'))
            ->middleware(async ($_, $_) ==> new Response('caught', 200));
        self::assertSame(
            'caught',
            await self::body($router, Request::create('foo/bar', 'GET')),
        );
    }

    // The alias names a middleware closure; withoutMiddleware() takes the
    // same closure in place of its class name.
    public async function testMiddlewareCanBeSkipped(): Awaitable<void> {
        $router = new Router();
        $groupTwo = self::middlewareGroupTwo();
        $router->aliasMiddleware('web', $groupTwo);
        $router->get('foo/bar', self::says('hello'))
            ->middleware(\Hacklar\MiddlewareReference::alias('web'))
            ->withoutMiddleware($groupTwo);
        self::assertSame(
            'hello',
            await self::body($router, Request::create('foo/bar', 'GET')),
        );
    }

    // RoutingTestMiddlewareGroupTwo: answers 'caught ' plus its parameter.
    private static function middlewareGroupTwo(): \HackCompat\Middleware {
        return async ($_, $_) ==> new Response('caught ', 200);
    }

    public async function testMiddlewareWorksIfControllerThrowsHttpResponseException(
    ): Awaitable<void> {
        // Before calling controller
        $router = new Router();
        $router->get('foo/bar', async $_ ==> {
            throw new \Illuminate\Http\Exceptions\HttpResponseException(
                new Response('hello', 200),
            );
        })
            ->middleware(async ($_, $_) ==> new Response('caught', 200));
        self::assertSame(
            'caught',
            await self::body($router, Request::create('foo/bar', 'GET')),
        );

        // After calling controller
        $router = new Router();
        $response = new Response('hello', 200);
        $router->get('foo/bar', async $_ ==> {
            throw new \Illuminate\Http\Exceptions\HttpResponseException(
                $response,
            );
        })
            ->middleware(async ($request, $next) ==> {
                self::assertSame($response, await $next($request));
                return new Response($response->body.' caught', 200);
            });
        self::assertSame(
            'hello caught',
            await self::body($router, Request::create('foo/bar', 'GET')),
        );
    }

    public async function testDefinedClosureMiddleware(): Awaitable<void> {
        $router = new Router();
        $router->get('foo/bar', self::says('hello'))
            ->middleware(\Hacklar\MiddlewareReference::alias('foo'));
        $router->aliasMiddleware(
            'foo',
            async ($_, $_) ==> new Response('caught', 200),
        );
        self::assertSame(
            'caught',
            await self::body($router, Request::create('foo/bar', 'GET')),
        );
    }

    // RoutingTestMiddlewareGroupOne: records that it ran.
    private static function middlewareGroupOne(
        Ref<bool> $ran,
    ): \HackCompat\Middleware {
        return async ($request, $next) ==> {
            $ran->value = true;
            return await $next($request);
        };
    }

    // Middleware aliases take no parameters here ("two:taylor"), so the
    // aliased middleware answers with the parameter written in.
    public async function testMiddlewareGroups(): Awaitable<void> {
        $ran = new Ref(false);
        $router = new Router();
        $router->get('foo/bar', self::says('hello'))
            ->middleware(\Hacklar\MiddlewareReference::group('web'));
        $router->aliasMiddleware(
            'two',
            async ($_, $_) ==> new Response('caught taylor', 200),
        );
        $router->middlewareGroup('web', vec[
            self::middlewareGroupOne($ran),
            \Hacklar\MiddlewareReference::alias('two'),
        ]);
        self::assertSame(
            'caught taylor',
            await self::body($router, Request::create('foo/bar', 'GET')),
        );
        self::assertTrue($ran->value);
    }

    public async function testMiddlewareGroupsCanReferenceOtherGroups(
    ): Awaitable<void> {
        $ran = new Ref(false);
        $router = new Router();
        $router->get('foo/bar', self::says('hello'))
            ->middleware(\Hacklar\MiddlewareReference::group('web'));
        $router->aliasMiddleware(
            'two',
            async ($_, $_) ==> new Response('caught abigail', 200),
        );
        $router->middlewareGroup('first', vec[
            \Hacklar\MiddlewareReference::alias('two'),
        ]);
        $router->middlewareGroup('web', vec[
            self::middlewareGroupOne($ran),
            \Hacklar\MiddlewareReference::group('first'),
        ]);
        self::assertSame(
            'caught abigail',
            await self::body($router, Request::create('foo/bar', 'GET')),
        );
        self::assertTrue($ran->value);
    }

    public async function testMiddlewareGroupsCannotReferenceItself(
    ): Awaitable<void> {
        $router = new Router();
        $router->get('foo/bar', self::says('hello'))
            ->middleware(\Hacklar\MiddlewareReference::group('web'));
        $router->middlewareGroup('web', vec[
            \Hacklar\MiddlewareReference::group('web'),
        ]);
        $error = null;
        try {
            await $router->dispatch(Request::create('foo/bar', 'GET'));
        } catch (\LogicException $e) {
            $error = $e->getMessage();
        }
        self::assertSame(
            '[web] middleware group is referencing itself.',
            $error,
        );
    }

    public async function testFluentRouteNamingWithinAGroup(): Awaitable<void> {
        $router = new Router();
        $router->group(
            shape('as' => 'foo.'),
            $router ==> {
                $router->get('bar', self::says('bar'))->name('bar');
            },
        );
        self::assertSame(
            'bar',
            await self::body($router, Request::create('bar', 'GET')),
        );
        self::assertSame('foo.bar', $router->currentRouteName());
    }

    // The controller action is a typed ControllerActions action.
    public function testRouteGetControllerClass(): void {
        $actions = ControllerActions::forType<RouteTestControllerStub>(
            new Container(),
            dict[
                'index' => (RouteTestControllerStub $c, Request $r) ==>
                    $c->index($r),
            ],
        );
        $router = new Router();
        $controllerRoute = $router->get('foo/bar', $actions->action('index'));
        $closureRoute = $router->get('foo', self::says('foo'));
        self::assertSame(
            RouteTestControllerStub::class,
            $controllerRoute->getControllerClass(),
        );
        self::assertNull($closureRoute->getControllerClass());
    }

    public function testResolvingBindingParameters(): void {
        $router = new Router();
        $route = $router->get('foo/{bar:slug}', self::says('foo'))->name('foo');
        self::assertSame('slug', $route->bindingFieldFor('bar'));
        $route = $router->get('foo/{bar:slug}/{baz}', self::says('foo'))
            ->name('foo');
        self::assertNull($route->bindingFieldFor('baz'));
    }

    public async function testQueryRoutesReceiveJsonBody(): Awaitable<void> {
        $router = new Router();
        $router->query(
            'products/search',
            async $_ ==> new Response(
                (string)$router->getCurrentRequest()?->input('filters.name'),
                200,
            ),
        );
        $request = Request::create(
            'products/search',
            'QUERY',
            dict[],
            dict[],
            dict[],
            dict['CONTENT_TYPE' => 'application/json'],
            (string)\json_encode(dict['filters' => dict['name' => 'taylor']]),
        );
        self::assertSame('taylor', await self::body($router, $request));
    }

    public async function testHeadDispatcher(): Awaitable<void> {
        $router = new Router();
        $router->match(
            vec[Method::GET, Method::POST],
            'foo',
            self::says('bar'),
        );
        $response = await $router->dispatch(Request::create('foo', 'OPTIONS'));
        self::assertSame(200, $response->status);
        self::assertSame('GET,HEAD,POST', $response->headers['Allow'] ?? null);
        $response = await $router->dispatch(Request::create('foo', 'HEAD'));
        self::assertSame(200, $response->status);
        self::assertEmpty($response->body);

        $router = new Router();
        $router->match(vec[Method::GET], 'foo', self::says('bar'));
        $response = await $router->dispatch(Request::create('foo', 'OPTIONS'));
        self::assertSame(200, $response->status);
        self::assertSame('GET,HEAD', $response->headers['Allow'] ?? null);

        $router = new Router();
        $router->match(vec[Method::POST], 'foo', self::says('bar'));
        $response = await $router->dispatch(Request::create('foo', 'OPTIONS'));
        self::assertSame(200, $response->status);
        self::assertSame('POST', $response->headers['Allow'] ?? null);
    }

    public function testNonGreedyMatches(): void {
        $route =
            new Route(vec[Method::GET], 'images/{id}.{ext}', self::handler());
        $request1 = Request::create('images/1.png', 'GET');
        self::assertTrue($route->matches($request1));
        $route->bind($request1);
        self::assertTrue($route->hasParameter('id'));
        self::assertFalse($route->hasParameter('foo'));
        self::assertSame('1', (string)$route->parameter('id'));
        self::assertSame('png', $route->parameter('ext'));
        $request2 = Request::create('images/12.png', 'GET');
        self::assertTrue($route->matches($request2));
        $route->bind($request2);
        self::assertSame('12', $route->parameter('id'));
        self::assertSame('png', $route->parameter('ext'));

        // Test parameter() default value
        $route = new Route(vec[Method::GET], 'foo/{foo?}', self::handler());
        $request3 = Request::create('foo', 'GET');
        self::assertTrue($route->matches($request3));
        $route->bind($request3);
        self::assertSame('bar', $route->parameter('foo', 'bar'));
    }

    public function testHasParameters(): void {
        $route =
            new Route(vec[Method::GET], 'images/{id}.{ext}', self::handler());
        $request1 = Request::create('images/1.png', 'GET');
        self::assertFalse($route->hasParameters());
        self::assertTrue($route->matches($request1));
        $route->bind($request1);
        self::assertTrue($route->hasParameters());
    }

    public function testForgetParameter(): void {
        $route =
            new Route(vec[Method::GET], 'images/{id}.{ext}', self::handler());
        $route->bind(Request::create('images/1.png', 'GET'));
        self::assertTrue($route->hasParameter('id'));
        self::assertTrue($route->hasParameter('ext'));
        $route->forgetParameter('id');
        self::assertFalse($route->hasParameter('id'));
        self::assertTrue($route->hasParameter('ext'));
    }

    public function testParameterNames(): void {
        $route =
            new Route(vec[Method::GET], 'images/{id}.{ext}', self::handler());
        self::assertSame(vec['id', 'ext'], $route->parameterNames());
        $route = new Route(vec[Method::GET], 'foo/{bar?}', self::handler());
        self::assertSame(vec['bar'], $route->parameterNames());
        $route = new Route(vec[Method::GET], '/', self::handler());
        self::assertSame(vec[], $route->parameterNames());
    }

    public function testParametersWithoutNulls(): void {
        foreach (
            vec[
                tuple('users/12/amir', dict['id' => '12', 'name' => 'amir']),
                tuple('users/12', dict['id' => '12']),
                tuple('users/', dict[]),
            ] as list($uri, $expected)
        ) {
            $route = new Route(
                vec[Method::GET],
                'users/{id?}/{name?}/',
                self::handler(),
            );
            $route->bind(Request::create($uri, 'GET'));
            self::assertEquals($expected, $route->parametersWithoutNulls());
        }
    }

    // The controller-string cases are left out; the closure case reads
    // the parameter with its default.
    public async function testRouteParametersDefaultValue(): Awaitable<void> {
        $router = new Router();
        $router->get(
            'foo/{bar?}',
            async $r ==>
                new Response((string)$r->route()?->parameter('bar', ''), 200),
        )
            ->defaults('bar', 'foo');
        self::assertSame(
            'foo',
            await self::body($router, Request::create('foo', 'GET')),
        );
        self::assertSame(
            'bar',
            await self::body($router, Request::create('foo/bar', 'GET')),
        );
    }

    // Laravel's '(.+)' constraint lets the leading optional parameter span
    // slashes; a catch-all parameter is the Hack form.
    public async function testLeadingParamDoesntReceiveForwardSlashOnEmptyPath(
    ): Awaitable<void> {
        $outerOne = new Ref<?string>('abc1234');
        $router = new Router();
        $router->get('{one...}', async $r ==> {
            $one = $r->route()?->parameter('one') as ?string;
            $outerOne->value = $one === '' ? null : $one;
            return new Response($one ?? '', 200);
        });
        self::assertSame(
            'foo',
            await self::body($router, Request::create('/foo', 'GET')),
        );
        self::assertSame(
            'foo/bar/baz',
            await self::body($router, Request::create('/foo/bar/baz', 'GET')),
        );
    }

    private static async function notFound(
        Router $router,
        Request $request,
    ): Awaitable<bool> {
        try {
            await $router->dispatch($request);
        } catch (\Hacklar\HttpError $e) {
            return $e->status === 404;
        }
        return false;
    }

    public async function testRoutesDontMatchNonMatchingPathsWithLeadingOptionals(
    ): Awaitable<void> {
        $router = new Router();
        $router->get('{baz?}', self::says('25'));
        self::assertTrue(
            await self::notFound($router, Request::create('foo/bar', 'GET')),
        );
    }

    public async function testCurrentRouteIsResetWhenTheNextRequestDoesNotMatch(
    ): Awaitable<void> {
        $router = new Router();
        $router->get(
            'invoices/{invoice}',
            async $r ==>
                new Response((string)$r->route()?->parameter('invoice'), 200),
        )
            ->name('invoices.show');
        self::assertSame(
            '123',
            await self::body($router, Request::create('invoices/123', 'GET')),
        );
        self::assertSame('invoices.show', $router->currentRouteName());
        self::assertTrue(
            await self::notFound($router, Request::create('missing', 'GET')),
        );
        self::assertNull($router->current());
        self::assertNull($router->currentRouteName());
        self::assertFalse($router->is('invoices.show'));
    }

    public async function testRoutesDontMatchNonMatchingDomain(
    ): Awaitable<void> {
        $router = new Router();
        $router->group(
            shape('domain' => 'api.foo.bar'),
            $router ==> {
                $router->get('foo/bar', self::says('hello'));
            },
        );
        self::assertTrue(await self::notFound(
            $router,
            Request::create('http://api.baz.boom/foo/bar', 'GET'),
        ));
    }

    public async function testRouteDomainRegistration(): Awaitable<void> {
        $router = new Router();
        $router->domain('api.foo.bar')->get('/foo/bar', self::says('hello'));
        self::assertSame(
            'hello',
            await self::body(
                $router,
                Request::create('http://api.foo.bar/foo/bar', 'GET'),
            ),
        );
    }

    // where() takes predicate closures in place of regex strings.
    public function testWherePatternsProperlyFilter(): void {
        $digits = (string $v) ==> \preg_match('/^[0-9]+$/D', $v) === 1;
        $oneOf = (string $v) ==> $v === '123' || $v === '456';
        $route = (string $uri, (function(string): bool) $bar) ==>
            (new Route(vec[Method::GET], $uri, self::handler()))
                ->where(dict['bar' => $bar]);

        self::assertTrue(
            $route('foo/{bar}', $digits)->matches(
                Request::create('foo/123', 'GET'),
            ),
        );
        self::assertFalse(
            $route('foo/{bar}', $digits)->matches(
                Request::create('foo/123abc', 'GET'),
            ),
        );
        self::assertTrue(
            $route('foo/{bar}', $oneOf)->matches(
                Request::create('foo/123', 'GET'),
            ),
        );
        self::assertFalse(
            $route('foo/{bar}', $oneOf)->matches(
                Request::create('foo/123abc', 'GET'),
            ),
        );

        // Optional
        self::assertTrue(
            $route('foo/{bar?}', $digits)->matches(
                Request::create('foo/123', 'GET'),
            ),
        );
        self::assertTrue(
            $route('foo/{bar?}/{baz?}', $digits)->matches(
                Request::create('foo/123', 'GET'),
            ),
        );
        self::assertTrue(
            $route('foo/{bar?}/{baz?}', $digits)->matches(
                Request::create('foo/123/foo', 'GET'),
            ),
        );
        self::assertFalse(
            $route('foo/{bar?}', $digits)->matches(
                Request::create('foo/123abc', 'GET'),
            ),
        );

        // Conditional
        $route = new Route(
            vec[Method::GET],
            '{subdomain}.awesome.test',
            self::handler(),
        );
        $route->when(
            true,
            ($route, $_) ==> $route->whereIn('subdomain', vec['one', 'two']),
        );
        self::assertFalse(
            $route->matches(Request::create('test.awesome.test', 'GET')),
        );
        self::assertTrue(
            $route->matches(Request::create('one.awesome.test', 'GET')),
        );
    }

    public function testDotDoesNotMatchEverything(): void {
        $route =
            new Route(vec[Method::GET], 'images/{id}.{ext}', self::handler());
        $request1 = Request::create('images/1.png', 'GET');
        self::assertTrue($route->matches($request1));
        $route->bind($request1);
        self::assertSame('1', (string)$route->parameter('id'));
        self::assertSame('png', $route->parameter('ext'));
        $request2 = Request::create('images/12.png', 'GET');
        self::assertTrue($route->matches($request2));
        $route->bind($request2);
        self::assertSame('12', $route->parameter('id'));
        self::assertSame('png', $route->parameter('ext'));
    }

    // Patterns are predicate closures, compared by key.
    public function testRouterPatternSetting(): void {
        $router = new Router();
        $router->pattern('test', $_ ==> true);
        self::assertSame(vec['test'], Vec\keys($router->getPatterns()));
        $router = new Router();
        $router->patterns(dict['test' => $_ ==> true, 'test2' => $_ ==> true]);
        self::assertSame(
            vec['test', 'test2'],
            Vec\keys($router->getPatterns()),
        );
    }

    // RouteGroup::merge() returns a shape; Laravel's null namespace and
    // prefix keys have no Hack counterpart. Group prefixes and router URIs
    // keep their leading slash here.
    public function testGroupMerging(): void {
        $merged = \Illuminate\Routing\RouteGroup::merge(
            shape('prefix' => 'baz'),
            shape('prefix' => 'foo/bar/'),
        );
        self::assertSame('/foo/bar/baz', $merged['prefix'] ?? null);
        self::assertEmpty($merged['where'] ?? dict[]);

        $merged = \Illuminate\Routing\RouteGroup::merge(
            shape('domain' => 'baz'),
            shape('domain' => 'foo'),
        );
        self::assertSame('baz', $merged['domain'] ?? null);

        $merged = \Illuminate\Routing\RouteGroup::merge(
            shape('as' => 'bar'),
            shape('as' => 'foo.'),
        );
        self::assertSame('foo.bar', $merged['as'] ?? null);

        $yes = (string $_) ==> true;
        $merged = \Illuminate\Routing\RouteGroup::merge(
            shape('where' => dict['var2' => $yes, 'var3' => $yes]),
            shape('where' => dict['var1' => $yes, 'var2' => $yes]),
        );
        self::assertSame(
            vec['var1', 'var2', 'var3'],
            Vec\keys($merged['where'] ?? dict[]),
        );

        $merged = \Illuminate\Routing\RouteGroup::merge(
            shape('where' => dict['var1' => $yes, 'var2' => $yes]),
            shape(),
        );
        self::assertSame(
            vec['var1', 'var2'],
            Vec\keys($merged['where'] ?? dict[]),
        );
    }

    public function testRouteGroupingWithAs(): void {
        $router = new Router();
        $router->group(
            shape('prefix' => 'foo', 'as' => 'Foo::'),
            $router ==> {
                $router->get('bar', self::says('hello'))->name('bar');
            },
        );
        self::assertSame(
            '/foo/bar',
            $router->getRoutes()->getByName('Foo::bar')?->uri(),
        );
    }

    public function testNestedRouteGroupingWithAs(): void {
        // nested with all layers present
        $router = new Router();
        $router->group(
            shape('prefix' => 'foo', 'as' => 'Foo::'),
            $router ==> {
                $router->group(
                    shape('prefix' => 'bar', 'as' => 'Bar::'),
                    $router ==> {
                        $router->get('baz', self::says('hello'))->name('baz');
                    },
                );
            },
        );
        self::assertSame(
            '/foo/bar/baz',
            $router->getRoutes()->getByName('Foo::Bar::baz')?->uri(),
        );
    }

    // Router::redirect() registers its own route over the unreachable one;
    // no container or URL generator is needed.
    private static async function redirectsTo(
        string $destination,
        int $status,
        bool $permanent = false,
    ): Awaitable<\Illuminate\Http\RedirectResponse> {
        $router = new Router();
        $router->get('contact_us', async $_ ==> {
            throw new \Exception('Route should not be reachable.');
        });
        if ($permanent) $router->permanentRedirect('contact_us', $destination);
        else $router->redirect('contact_us', $destination, $status);
        $response =
            await $router->dispatch(Request::create('contact_us', 'GET'));
        return $response as \Illuminate\Http\RedirectResponse;
    }

    public async function testRouteRedirect(): Awaitable<void> {
        $response = await self::redirectsTo('contact', 302);
        self::assertTrue($response->isRedirect('contact'));
        self::assertSame(302, $response->getStatusCode());
    }

    public async function testRouteRedirectRetainsExistingStartingForwardSlash(
    ): Awaitable<void> {
        $response = await self::redirectsTo('/contact', 302);
        self::assertTrue($response->isRedirect('/contact'));
        self::assertSame(302, $response->getStatusCode());
    }

    public async function testRouteRedirectStripsMissingStartingForwardSlash(
    ): Awaitable<void> {
        $response = await self::redirectsTo('contact', 302);
        self::assertTrue($response->isRedirect('contact'));
        self::assertSame(302, $response->getStatusCode());
    }

    public async function testRouteRedirectWithCustomStatus(): Awaitable<void> {
        $response = await self::redirectsTo('contact', 301);
        self::assertTrue($response->isRedirect('contact'));
        self::assertSame(301, $response->getStatusCode());
    }

    public async function testRoutePermanentRedirect(): Awaitable<void> {
        $response = await self::redirectsTo('contact', 302, true);
        self::assertTrue($response->isRedirect('contact'));
        self::assertSame(301, $response->getStatusCode());
    }

    // Handlers return a Response; Router::toResponse() is the conversion
    // Laravel applies to a closure's return value.
    public function testResponseIsReturned(): void {
        $response =
            Router::toResponse(Request::create('foo/bar', 'GET'), 'hello');
        self::assertFalse($response is \Illuminate\Http\JsonResponse);
        self::assertSame('hello', $response->body);
    }

    public function testJsonResponseIsReturned(): void {
        $response = Router::toResponse(
            Request::create('foo/bar', 'GET'),
            vec['foo', 'bar'],
        );
        self::assertSame('["foo","bar"]', $response->body);
        self::assertSame(
            'application/json',
            $response->headers['Content-Type'] ?? null,
        );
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
