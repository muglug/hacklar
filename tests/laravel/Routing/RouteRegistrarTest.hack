namespace Hacklar\Test\Laravel\Routing;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type Hacklar\{Method, MiddlewareReference};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\{Route, Router};

/**
 * Port of cases from laravel/framework tests/Routing/RouteRegistrarTest.php.
 *
 * Hack-forced differences:
 * - Middleware names are MiddlewareReference aliases, and Route's
 *   middleware() only adds middleware; gatherMiddleware() reads it back.
 * - where() constraints are callbacks rather than regex strings, so the
 *   where() cases check matching instead of comparing patterns.
 * - Actions are handlers; the 'Controller@method' strings of the PHP test
 *   become handlers where only the URI, name or domain is checked.
 * - getRoute() is the last route of getRoutes(), as Laravel's
 *   last($router->getRoutes()->get()).
 *
 * Left out:
 * - The namespace group key, string, array and invokable controller
 *   actions and group controllers named by string (actions are typed
 *   handlers or ControllerActions): testNullNamespaceIsRespected,
 *   testCanRegisterRouteWithArrayAndClosureAction,
 *   testCanRegisterRouteWithArrayAndClosureUsesAction,
 *   testCanRegisterRouteWithControllerAction,
 *   testCanRegisterRouteWithControllerActionArray,
 *   testCanRegisterNamespacedGroupRouteWithControllerActionArray,
 *   testCanRegisterRouteWithArrayAndControllerAction,
 *   testCanRegisterGroupWithNamespace, testCanRegisterGroupWithController,
 *   testCanOverrideGroupControllerWithStringSyntax,
 *   testCanOverrideGroupControllerWithClosureSyntax,
 *   testCanOverrideGroupControllerWithInvokableControllerSyntax,
 *   testWillUseTheLatestGroupController,
 *   testCanOverrideGroupControllerWithArraySyntax,
 *   testCanSetRouteNameWithNonCallableControllerActionArray.
 * - Stringable and null middleware (middleware is a closure or a
 *   MiddlewareReference): testMiddlewareAsStringableObject,
 *   testMiddlewareAsStringableObjectOnRouteInstance,
 *   testMiddlewareAsArrayWithStringables, testMiddlewareAsNull,
 *   testCanRegisterGroupWithStringableMiddleware,
 *   testResourceWithMiddlewareAsStringable.
 * - Group can() takes the Authorize middleware, which carries the models,
 *   so the 'can:' strings are not compared: testCanSetMiddlewareCanOnGroups
 *   and testCanSetMiddlewareCanNestedOnGroups check the added middleware,
 *   and testCanSetMiddlewareCanWithModelsOnGroups is left out.
 *   testCanSetMissingOnGroups is a Hack addition for group missing().
 * - withTrashed() on routes is covered with model bindings in
 *   RoutingRouteTest: testGetRouteWithTrashed.
 * - Backed enums as names and domains (both are strings):
 *   testCanSetRouteNameUsingStringBackedEnum,
 *   testCannotSetRouteNameUsingIntegerBackedEnum,
 *   testCanSetRouteDomainUsingStringBackedEnum,
 *   testCannotSetRouteDomainUsingIntegerBackedEnum.
 * - Metadata is typed as a dict, so the non-array check cannot happen:
 *   testRouteMetadataAttributeRequiresArray;
 *   testRegisteringNonApprovedAttributesThrows (each attribute is its own
 *   method).
 * - Resources and singletons registered from a controller class name;
 *   resources take typed actions here and tests/resource_routes.hack and
 *   the ResourceRegistrar port cover them: testCanRegisterResource,
 *   testCanSetRouteMetadataOnResource, testCanSetRouteMetadataOnResourceGroup,
 *   testCanSetRouteMetadataOnApiResource,
 *   testCanRegisterResourcesWithExceptOption,
 *   testCanRegisterResourcesWithOnlyOption,
 *   testCanRegisterResourcesWithoutOption,
 *   testCanRegisterResourceWithMissingOption,
 *   testCanAccessRegisteredResourceRoutesAsRouteCollection,
 *   testCanLimitMethodsOnRegisteredResource,
 *   testCanExcludeMethodsOnRegisteredResource,
 *   testCanLimitAndExcludeMethodsOnRegisteredResource,
 *   testCanSetShallowOptionOnRegisteredResource,
 *   testCanSetScopedOptionOnRegisteredResource,
 *   testCanExcludeMethodsOnRegisteredApiResource,
 *   testCanRegisterApiResourcesWithExceptOption,
 *   testCanRegisterApiResourcesWithOnlyOption,
 *   testCanRegisterApiResourcesWithoutOption, testUserCanRegisterApiResource,
 *   testUserCanRegisterApiResourceWithExceptOption,
 *   testUserCanRegisterApiResourceWithOnlyOption,
 *   testCanNameRoutesOnRegisteredResource,
 *   testCanOverrideParametersOnRegisteredResource,
 *   testCanSetMiddlewareOnRegisteredResource,
 *   testCanSetMiddlewareForSpecifiedMethodsOnRegisteredResource,
 *   testResourceWithoutMiddlewareRegistration,
 *   testCanSetExcludedMiddlewareForSpecifiedMethodsOnRegisteredResource,
 *   testResourceWheres, testCanRegisterSingleton,
 *   testCanSetRouteMetadataOnSingleton, testCanRegisterApiSingleton,
 *   testCanSetRouteMetadataOnApiSingleton, testCanRegisterCreatableSingleton,
 *   testCanRegisterCreatableApiSingleton, testSingletonCreatableNotDestroyable,
 *   testApiSingletonCreatableNotDestroyable, testSingletonCanBeDestroyable,
 *   testApiSingletonCanBeDestroyable, testSingletonCanBeOnlyCreatable,
 *   testApiSingletonCanBeOnlyCreatable,
 *   testSingletonDoesntAllowIncludingUnsupportedMethods,
 *   testApiSingletonCanIncludeAnySingletonMethods,
 *   testCanSetMiddlewareForSpecifiedMethodsOnRegisteredSingletonResource,
 *   testCanSetExcludedMiddlewareForSpecifiedMethodsOnRegisteredSingletonResource.
 */
final class RouteRegistrarTest extends TestCase {
    <<__LateInit>> private Router $router;

    <<__Override>>
    protected function setUp(): void {
        $this->router = new Router();
    }

    public async function testMiddlewareFluentRegistration(): Awaitable<void> {
        $this->router
            ->middleware(vec[self::alias('one'), self::alias('two')])
            ->get('users', self::respond('all-users'));
        await $this->seeResponse('all-users', Request::create('users', 'GET'));
        self::assertEquals(
            vec[self::alias('one'), self::alias('two')],
            $this->getRoute()->gatherMiddleware(),
        );

        $this->router
            ->middleware(vec[self::alias('three'), self::alias('four')])
            ->get('users', self::respond('all-users'));
        await $this->seeResponse('all-users', Request::create('users', 'GET'));
        self::assertEquals(
            vec[self::alias('three'), self::alias('four')],
            $this->getRoute()->gatherMiddleware(),
        );

        $this->router
            ->get('users', self::respond('all-users'))
            ->middleware(vec[self::alias('five'), self::alias('six')]);
        await $this->seeResponse('all-users', Request::create('users', 'GET'));
        self::assertEquals(
            vec[self::alias('five'), self::alias('six')],
            $this->getRoute()->gatherMiddleware(),
        );

        $this->router
            ->middleware(self::alias('seven'))
            ->get('users', self::respond('all-users'));
        await $this->seeResponse('all-users', Request::create('users', 'GET'));
        self::assertEquals(
            vec[self::alias('seven')],
            $this->getRoute()->gatherMiddleware(),
        );
    }

    public async function testWithoutMiddlewareRegistration(): Awaitable<void> {
        $this->router
            ->middleware(vec[self::alias('one'), self::alias('two')])
            ->get('users', self::respond('all-users'))
            ->withoutMiddleware(self::alias('one'));
        await $this->seeResponse('all-users', Request::create('users', 'GET'));
        self::assertEquals(
            vec[self::alias('one')],
            $this->getRoute()->excludedMiddleware(),
        );
    }

    public function testFallbackRoute(): void {
        $route = $this->router->fallback(self::respond('milwad'));
        self::assertTrue($route->isFallback);
    }

    public async function testCanRegisterGetRouteWithClosureAction(
    ): Awaitable<void> {
        $this->router
            ->middleware(self::alias('get-middleware'))
            ->get('users', self::respond('all-users'));
        await $this->seeResponse('all-users', Request::create('users', 'GET'));
        $this->seeMiddleware('get-middleware');
    }

    public async function testCanRegisterPostRouteWithClosureAction(
    ): Awaitable<void> {
        $this->router
            ->middleware(self::alias('post-middleware'))
            ->post('users', self::respond('saved'));
        await $this->seeResponse('saved', Request::create('users', 'POST'));
        $this->seeMiddleware('post-middleware');
    }

    // The controller action is a typed handler here.
    public async function testCanRegisterQueryRouteWithControllerAction(
    ): Awaitable<void> {
        $this->router
            ->middleware(self::alias('query-middleware'))
            ->query('users', self::respond('controller'));
        await $this->seeResponse(
            'controller',
            Request::create('users', 'QUERY'),
        );
        $this->seeMiddleware('query-middleware');
    }

    public async function testCanRegisterAnyRouteWithClosureAction(
    ): Awaitable<void> {
        $this->router
            ->middleware(self::alias('test-middleware'))
            ->any('users', self::respond('anything'));
        await $this->seeResponse('anything', Request::create('users', 'PUT'));
        $this->seeMiddleware('test-middleware');
    }

    public async function testCanRegisterMatchRouteWithClosureAction(
    ): Awaitable<void> {
        $this->router
            ->middleware(self::alias('match-middleware'))
            ->match(vec[Method::DELETE], 'users', self::respond('deleted'));
        await $this->seeResponse('deleted', Request::create('users', 'DELETE'));
        $this->seeMiddleware('match-middleware');
    }

    public async function testCanRegisterGroupWithMiddleware(
    ): Awaitable<void> {
        $this->router
            ->middleware(self::alias('group-middleware'))
            ->group($router ==> {
                $router->get('users', self::respond('all-users'));
            });
        await $this->seeResponse('all-users', Request::create('users', 'GET'));
        $this->seeMiddleware('group-middleware');
    }

    public async function testCanRegisterGroupWithoutMiddleware(
    ): Awaitable<void> {
        $this->router
            ->withoutMiddleware(self::alias('one'))
            ->group($router ==> {
                $router->get('users', self::respond('all-users'))
                    ->middleware(vec[self::alias('one'), self::alias('two')]);
            });
        await $this->seeResponse('all-users', Request::create('users', 'GET'));
        self::assertEquals(
            vec[self::alias('one')],
            $this->getRoute()->excludedMiddleware(),
        );
    }

    public function testCanRegisterGroupWithPrefix(): void {
        $this->router
            ->prefix('api')
            ->group($router ==> {
                $router->get('users', self::respond('index'));
            });
        self::assertSame('/api/users', $this->getRoute()->uri());
    }

    public async function testCanRegisterGroupWithPrefixAndWhere(
    ): Awaitable<void> {
        $this->router
            ->prefix('foo/{bar}')
            ->where(
                dict[
                    'bar' => (string $value) ==>
                        Regex\matches($value, re'/^[0-9]+$/'),
                ],
            )
            ->group($router ==> {
                $router->get('here', self::respond('good'));
            });
        await $this->seeResponse(
            'good',
            Request::create('foo/12345/here', 'GET'),
        );
        self::assertFalse(
            $this->getRoute()->matches(Request::create('foo/abc/here', 'GET')),
        );
    }

    public function testCanRegisterGroupWithNamePrefix(): void {
        $this->router
            ->name('api.')
            ->group($router ==> {
                $router->get('users', self::respond('index'))->name('users');
            });
        self::assertSame('api.users', $this->getRoute()->getName());
    }

    public function testCanRegisterGroupWithDomain(): void {
        $this->router
            ->domain('{account}.myapp.com')
            ->group($router ==> {
                $router->get('users', self::respond('index'));
            });
        self::assertSame('{account}.myapp.com', $this->getRoute()->getDomain());
    }

    public function testCanRegisterGroupWithDomainAndNamePrefix(): void {
        $this->router
            ->domain('{account}.myapp.com')
            ->name('api.')
            ->group($router ==> {
                $router->get('users', self::respond('index'))->name('users');
            });
        self::assertSame('{account}.myapp.com', $this->getRoute()->getDomain());
        self::assertSame('api.users', $this->getRoute()->getName());
    }

    public async function testRouteGroupingWithoutPrefix(): Awaitable<void> {
        $this->router->group(shape(), $router ==> {
            $router->prefix('bar')
                ->get('baz', self::respond('hello'))
                ->name('baz');
        });
        await $this->seeResponse('hello', Request::create('bar/baz', 'GET'));
    }

    public function testRouteGroupChaining(): void {
        $this->router
            ->prefix('')
            ->group($router ==> {
                $router->get('foo', self::respond('hello'));
            })
            ->group($router ==> {
                $router->get('bar', self::respond('goodbye'));
            });

        $routeCollection = $this->router->getRoutes();

        self::assertSame(
            'foo',
            $routeCollection->match(Request::create('foo', 'GET'))->uri(),
        );
        self::assertSame(
            'bar',
            $routeCollection->match(Request::create('bar', 'GET'))->uri(),
        );
    }

    public function testCanSetWithoutScopedBindings(): void {
        $route = $this->router
            ->withoutScopedBindings()
            ->get('users', self::respond('all-users'));
        self::assertTrue($route->preventsScopedBindings());
    }

    public function testCanSetWithoutScopedBindingsOnGroup(): void {
        $this->router->withoutScopedBindings()->group($router ==> {
            $router->get('foo', self::respond('hello'));
        });
        $route = $this->router->getRoutes()->getRoutes()[0];
        self::assertTrue($route->preventsScopedBindings());
    }

    public function testCanSetScopeBindings(): void {
        $route = $this->router
            ->scopeBindings()
            ->get('users', self::respond('all-users'));
        self::assertTrue($route->enforcesScopedBindings());
    }

    public function testCanSetScopeBindingsOnGroup(): void {
        $this->router->scopeBindings()->group($router ==> {
            $router->get('foo', self::respond('hello'));
        });
        $route = $this->router->getRoutes()->getRoutes()[0];
        self::assertTrue($route->enforcesScopedBindings());
    }

    public function testCanSetRouteMetadataOnGroup(): void {
        $this->router
            ->metadata(
                dict['head' => dict['robots' => vec['noindex', 'nofollow']]],
            )
            ->group($router ==> {
                $router
                    ->metadata(dict['head' => dict['title' => 'Users']])
                    ->get('users', self::respond('all-users'));
            });

        $route = $this->router->getRoutes()->getRoutes()[0];
        self::assertEquals(
            dict['robots' => vec['noindex', 'nofollow'], 'title' => 'Users'],
            $route->getMetadata('head'),
        );
    }

    public function testGroupWhereNumberRegistrationOnRouteRegistrar(): void {
        $this->router
            ->prefix('/{foo}/{bar}')
            ->whereNumber(vec['foo', 'bar'])
            ->group($router ==> {
                $router->get('/', self::respond('numbers'));
            });

        $this->router
            ->prefix('/api/{bar}/{foo}')
            ->whereNumber(vec['bar', 'foo'])
            ->group($router ==> {
                $router->get('/', self::respond('numbers'));
            });

        foreach ($this->router->getRoutes()->getRoutes() as $route) {
            self::assertTrue(
                C\contains_key($route->wheres, 'foo') &&
                    C\contains_key($route->wheres, 'bar'),
            );
        }
    }

    public function testGroupWhereAlphaRegistrationOnRouteRegistrar(): void {
        $this->router
            ->prefix('/{foo}/{bar}')
            ->whereAlpha(vec['foo', 'bar'])
            ->group($router ==> {
                $router->get('/', self::respond('letters'));
            });

        $route = $this->getRoute();
        self::assertTrue($route->matches(Request::create('/abc/def', 'GET')));
        self::assertFalse($route->matches(Request::create('/abc/123', 'GET')));
    }

    public function testGroupWhereInRegistrationOnRouter(): void {
        $this->router
            ->prefix('/{foo}/{bar}')
            ->whereIn(vec['foo', 'bar'], vec['one', 'two'])
            ->group($router ==> {
                $router->get('/', self::respond('in'));
            });

        $route = $this->getRoute();
        self::assertTrue($route->matches(Request::create('/one/two', 'GET')));
        self::assertFalse(
            $route->matches(Request::create('/one/three', 'GET')),
        );
    }

    public async function testCanSetRouteName(): Awaitable<void> {
        $this->router
            ->as('users.index')
            ->get('users', self::respond('all-users'));
        await $this->seeResponse('all-users', Request::create('users', 'GET'));
        self::assertSame('users.index', $this->getRoute()->getName());
    }

    public async function testCanSetRouteNameUsingNameAlias(): Awaitable<void> {
        $this->router
            ->name('users.index')
            ->get('users', self::respond('all-users'));
        await $this->seeResponse('all-users', Request::create('users', 'GET'));
        self::assertSame('users.index', $this->getRoute()->getName());
    }

    public function testPushMiddlewareToGroup(): void {
        $this->router->middlewareGroup('web', vec[]);
        $this->router
            ->pushMiddlewareToGroup('web', self::alias('test-middleware'));
        self::assertEquals(
            vec[self::alias('test-middleware')],
            $this->router->getMiddlewareGroups()['web'] ?? null,
        );
    }

    public function testPushMiddlewareToGroupUnregisteredGroup(): void {
        $this->router
            ->pushMiddlewareToGroup('web', self::alias('test-middleware'));
        self::assertEquals(
            vec[self::alias('test-middleware')],
            $this->router->getMiddlewareGroups()['web'] ?? null,
        );
    }

    public function testPushMiddlewareToGroupDuplicatedMiddleware(): void {
        $this->router
            ->pushMiddlewareToGroup('web', self::alias('test-middleware'));
        $this->router
            ->pushMiddlewareToGroup('web', self::alias('test-middleware'));
        self::assertEquals(
            vec[self::alias('test-middleware')],
            $this->router->getMiddlewareGroups()['web'] ?? null,
        );
    }

    public function testCanRemoveMiddlewareFromGroup(): void {
        $this->router
            ->pushMiddlewareToGroup('web', self::alias('test-middleware'));
        $this->router
            ->removeMiddlewareFromGroup('web', self::alias('test-middleware'));
        self::assertSame(
            vec[],
            $this->router->getMiddlewareGroups()['web'] ?? null,
        );
    }

    public function testCanRemoveMiddlewareFromGroupNotUnregisteredMiddleware(
    ): void {
        $this->router->middlewareGroup('web', vec[]);
        $this->router->removeMiddlewareFromGroup(
            'web',
            self::alias('different-test-middleware'),
        );
        self::assertSame(
            vec[],
            $this->router->getMiddlewareGroups()['web'] ?? null,
        );
    }

    public function testCanRemoveMiddlewareFromGroupUnregisteredGroup(): void {
        $this->router
            ->removeMiddlewareFromGroup('web', self::alias('test-middleware'));
        self::assertSame(dict[], $this->router->getMiddlewareGroups());
    }

    // where() constraints are predicates, so each registration case checks
    // the keys it sets and what the route matches.
    private function routesMatch(
        vec<string> $keys,
        string $good,
        string $bad,
    ): void {
        foreach ($this->router->getRoutes()->getRoutes() as $route) {
            self::assertEquals($keys, Vec\sort(Vec\keys($route->wheres)));
            $uri = Str\replace_every(
                $route->uri(),
                dict['{foo}' => $good, '{bar}' => $good],
            );
            self::assertTrue($route->matches(Request::create($uri, 'GET')));
            $uri = Str\replace_every(
                $route->uri(),
                dict['{foo}' => $bad, '{bar}' => $good],
            );
            self::assertFalse($route->matches(Request::create($uri, 'GET')));
        }
    }

    public function testWhereNumberRegistration(): void {
        $this->router
            ->get('/{foo}/{bar}', self::respond(''))
            ->whereNumber(vec['foo', 'bar']);
        $this->router
            ->get('/api/{bar}/{foo}', self::respond(''))
            ->whereNumber(vec['bar', 'foo']);
        $this->routesMatch(vec['bar', 'foo'], '123', 'abc');
    }

    public function testWhereAlphaRegistration(): void {
        $this->router
            ->get('/{foo}/{bar}', self::respond(''))
            ->whereAlpha(vec['foo', 'bar']);
        $this->router
            ->get('/api/{bar}/{foo}', self::respond(''))
            ->whereAlpha(vec['bar', 'foo']);
        $this->routesMatch(vec['bar', 'foo'], 'abc', 'a1');
    }

    public function testWhereAlphaNumericRegistration(): void {
        $this->router
            ->get('/{foo}', self::respond(''))
            ->whereAlphaNumeric(vec['1a2b3c']);
        foreach ($this->router->getRoutes()->getRoutes() as $route) {
            self::assertEquals(vec['1a2b3c'], Vec\keys($route->wheres));
            $allows = $route->wheres['1a2b3c'] ?? null;
            self::assertTrue($allows is nonnull && $allows('a1B2'));
            self::assertFalse($allows is nonnull && $allows('a-1'));
        }
    }

    public function testWhereUlidRegistration(): void {
        $this->router->get('/{foo}', self::respond(''))->whereUlid('foo');
        $route = $this->getRoute();
        self::assertTrue(
            $route->matches(
                Request::create('/01ARZ3NDEKTSV4RRFFQ69G5FAV', 'GET'),
            ),
        );
        self::assertFalse(
            $route->matches(
                Request::create('/01ARZ3NDEKTSV4RRFFQ69G5FA', 'GET'),
            ),
        );
        self::assertFalse(
            $route->matches(
                Request::create('/01ARZ3NDEKTSV4RRFFQ69G5FAI', 'GET'),
            ),
        );
        self::assertFalse(
            $route->matches(
                Request::create('/81ARZ3NDEKTSV4RRFFQ69G5FAV', 'GET'),
            ),
        );
    }

    public function testWhereUuidRegistration(): void {
        $this->router->get('/{foo}', self::respond(''))->whereUuid('foo');
        $route = $this->getRoute();
        self::assertTrue(
            $route->matches(
                Request::create('/2cd90b6d-3c34-4a0a-9d0d-9d0b7b1a2e6f', 'GET'),
            ),
        );
        self::assertTrue(
            $route->matches(
                Request::create('/2CD90B6D-3C34-4A0A-9D0D-9D0B7B1A2E6F', 'GET'),
            ),
        );
        self::assertFalse(
            $route->matches(
                Request::create('/2cd90b6d3c344a0a9d0d9d0b7b1a2e6f', 'GET'),
            ),
        );
        self::assertFalse(
            $route->matches(
                Request::create('/2cd90b6d-3c34-4a0a-9d0d-9d0b7b1a2e6', 'GET'),
            ),
        );
    }

    public function testWhereInRegistration(): void {
        $this->router
            ->get('/{foo}/{bar}', self::respond(''))
            ->whereIn(vec['foo', 'bar'], vec['one', 'two']);
        $this->router
            ->get('/api/{bar}/{foo}', self::respond(''))
            ->whereIn(vec['bar', 'foo'], vec['one', 'two']);
        $this->routesMatch(vec['bar', 'foo'], 'one', 'three');
    }

    // Laravel passes the enum's cases; here their values.
    public function testWhereInEnumRegistration(): void {
        $this->router
            ->get('/posts/{category}', self::respond(''))
            ->whereIn('category', vec['fruits', 'people']);
        $route = $this->getRoute();
        self::assertFalse(
            $route->matches(Request::create('/posts/invalid-value', 'GET')),
        );
        foreach (vec['fruits', 'people'] as $value) {
            self::assertTrue(
                $route->matches(Request::create('/posts/'.$value, 'GET')),
            );
        }
    }

    public function testGroupWhereAlphaNumericRegistrationOnRouteRegistrar(
    ): void {
        $this->router
            ->prefix('/{foo}')
            ->whereAlphaNumeric(vec['1a2b3c'])
            ->group($router ==> {
                $router->get('/', self::respond(''));
            });
        foreach ($this->router->getRoutes()->getRoutes() as $route) {
            self::assertEquals(vec['1a2b3c'], Vec\keys($route->wheres));
        }
    }

    public function testGroupWhereInRegistrationOnRouteRegistrar(): void {
        $this->router
            ->prefix('/{foo}/{bar}')
            ->whereIn(vec['foo', 'bar'], vec['one', 'two'])
            ->group($router ==> {
                $router->get('/', self::respond(''));
            });
        $this->router
            ->prefix('/api/{bar}/{foo}')
            ->whereIn(vec['bar', 'foo'], vec['one', 'two'])
            ->group($router ==> {
                $router->get('/', self::respond(''));
            });
        $this->routesMatch(vec['bar', 'foo'], 'two', 'three');
    }

    public function testGroupWhereAlphaNumericRegistrationOnRouter(): void {
        $this->router
            ->whereAlphaNumeric(vec['1a2b3c'])
            ->prefix('/{foo}')
            ->group($router ==> {
                $router->get('/', self::respond(''));
            });
        foreach ($this->router->getRoutes()->getRoutes() as $route) {
            self::assertEquals(vec['1a2b3c'], Vec\keys($route->wheres));
        }
    }

    public function testResourceWithTrashed(): void {
        $handler = self::respond('ok');
        $this->router
            ->pendingResource(
                'users',
                null,
                shape('index' => $handler, 'destroy' => $handler),
            )
            ->only(vec['index', 'destroy'])
            ->withTrashed(vec['index', 'destroy'])
            ->register();

        $routes = $this->router->getRoutes()->getRoutes();
        self::assertCount(2, $routes);
        foreach ($routes as $route)
            self::assertTrue($route->allowsTrashedBindings());
    }

    // Hack addition: the default trashed actions and resource metadata.
    public function testResourceTrashedDefaultsAndMetadata(): void {
        $handler = self::respond('ok');
        $this->router
            ->pendingResource(
                'users',
                null,
                shape('index' => $handler, 'show' => $handler),
            )
            ->only(vec['index', 'show'])
            ->withTrashed()
            ->metadata(dict['head' => dict['title' => 'Users']])
            ->register();

        $routes = $this->router->getRoutes()->getRoutes();
        self::assertFalse($routes[0]->allowsTrashedBindings());
        self::assertTrue($routes[1]->allowsTrashedBindings());
        self::assertEquals('Users', $routes[1]->getMetadata('head.title'));
    }

    public function testSetFallbackRoute(): void {
        $route = $this->router->fallback(self::respond('milwad'));
        $route->setFallback(false);
        self::assertFalse($route->isFallback);
        $route->setFallback(true);
        self::assertTrue($route->isFallback);
    }

    public function testRouteMetadataListValuesReplaceParentValues(): void {
        $this->router
            ->metadata(dict['head' => dict['robots' => vec['index', 'follow']]])
            ->group($router ==> {
                $router
                    ->metadata(dict['head' => dict['robots' => vec['noindex']]])
                    ->get('users', self::respond('all-users'));
            });
        $route = $this->router->getRoutes()->getRoutes()[0];
        self::assertEquals(vec['noindex'], $route->getMetadata('head.robots'));
    }

    public function testCanSetRouteMetadataOnGroupUsingArraySyntax(): void {
        $this->router->group(
            shape('metadata' => dict['head' => dict['title' => 'Users']]),
            $router ==> {
                $router->get('users', self::respond('all-users'));
            },
        );
        $route = $this->router->getRoutes()->getRoutes()[0];
        self::assertEquals(
            dict['title' => 'Users'],
            $route->getMetadata('head'),
        );
    }

    public function testEmptyRouteMetadataArrayReplacesParentValue(): void {
        $this->router
            ->metadata(dict['head' => dict['title' => 'Users']])
            ->group($router ==> {
                $router->metadata(dict['head' => dict[]])
                    ->get('users', self::respond('all-users'));
            });
        $route = $this->router->getRoutes()->getRoutes()[0];
        self::assertEquals(dict[], $route->getMetadata('head'));
    }

    // Middleware is not in an action array, so only the metadata side of
    // testRouteMetadataDoesNotCollideWithRouteActions applies.
    public function testRouteMetadataDoesNotCollideWithRouteActions(): void {
        $route = $this->router
            ->middleware(self::alias('web'))
            ->metadata(dict['middleware' => 'metadata'])
            ->get('users', self::respond('all-users'));
        self::assertSame('metadata', $route->getMetadata('middleware'));
        self::assertEquals(vec[self::alias('web')], $route->gatherMiddleware());
    }

    public function testRouteMetadataMergesThroughDeeplyNestedGroups(): void {
        $this->router
            ->metadata(dict[
                'head' => dict[
                    'title' => 'Outer',
                    'description' => 'Outer description',
                ],
            ])
            ->group($router ==> {
                $router->metadata(dict[
                    'head' => dict['title' => 'Middle', 'author' => 'Taylor'],
                ])
                    ->group($router ==> {
                        $router
                            ->metadata(dict['head' => dict['title' => 'Inner']])
                            ->get('users', self::respond('all-users'));
                    });
            });
        $route = $this->router->getRoutes()->getRoutes()[0];
        self::assertEquals(
            dict[
                'title' => 'Inner',
                'description' => 'Outer description',
                'author' => 'Taylor',
            ],
            $route->getMetadata('head'),
        );
    }

    public function testSetMetadataReplacesExistingMetadata(): void {
        $route = $this->router
            ->metadata(dict[
                'head' =>
                    dict['title' => 'Original', 'description' => 'Goes away'],
            ])
            ->get('users', self::respond('all-users'));
        $route->setMetadata(dict['head' => dict['title' => 'Replaced']]);
        self::assertEquals(
            dict['head' => dict['title' => 'Replaced']],
            $route->getMetadata(),
        );
    }

    public function testCanSetMiddlewareCanOnGroups(): void {
        $this->router
            ->can('test', self::authorize())
            ->group($router ==> {
                $router->get('/', self::respond('home'));
            });

        self::assertCount(1, $this->getRoute()->gatherMiddleware());
    }

    public function testCanSetMiddlewareCanNestedOnGroups(): void {
        $this->router
            ->can('access-admin', self::authorize())
            ->group($router ==> {
                $router->can('edit', self::authorize())
                    ->group($router ==> {
                        $router->get(
                            '/post/{post}/edit',
                            self::respond('edit'),
                        );
                    });
            });

        self::assertCount(2, $this->getRoute()->gatherMiddleware());
    }

    public function testCanSetMissingOnGroups(): void {
        $missing = async ($_, $_) ==> new Response('missing');
        $this->router
            ->missing($missing)
            ->group($router ==> {
                $router->get('users/{user}', self::respond('user'));
                $router->get('posts/{post}', self::respond('post'))
                    ->missing(async ($_, $_) ==> new Response('own'));
            });
        $routes = $this->router->getRoutes()->get();

        self::assertSame($missing, $routes[0]->getMissing());
        self::assertNotNull($routes[1]->getMissing());
        self::assertNotSame($missing, $routes[1]->getMissing());

        $this->router->get('other', self::respond('other'));
        self::assertNull($this->getRoute()->getMissing());
    }

    private static function authorize(
    ): \Illuminate\Auth\Middleware\Authorize<null> {
        return new \Illuminate\Auth\Middleware\Authorize(
            new \Illuminate\Auth\Access\Gate<null>(() ==> null),
            $_ ==> null,
        );
    }

    private function getRoute(): Route {
        $routes = $this->router->getRoutes()->get();
        return $routes[C\count($routes) - 1];
    }

    private function seeMiddleware(string $middleware): void {
        self::assertEquals(
            self::alias($middleware),
            $this->getRoute()->gatherMiddleware()[0],
        );
    }

    private async function seeResponse(
        string $content,
        Request $request,
    ): Awaitable<void> {
        $route = $this->getRoute();

        self::assertTrue($route->matches($request));

        self::assertSame(
            $content,
            (await $route->bind($request)->run($request))->body,
        );
    }

    private static function alias(string $name): MiddlewareReference {
        return MiddlewareReference::alias($name);
    }

    private static function respond(string $body): (function(
        Request,
    ): Awaitable<Response>) {
        return async $_ ==> new Response($body, 200);
    }
}

<<__EntryPoint>>
async function laravel_route_registrar_test(): Awaitable<void> {
    await (new RouteRegistrarTest())->run();
}
