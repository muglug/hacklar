namespace Hacklar\Test\Laravel\Routing;

use namespace HH\Lib\{C, Regex};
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
 * Left out: the namespace, stringable and null middleware, withTrashed,
 * 'can', backed-enum name and domain, and controller-string cases (no
 * string actions, enum attributes or __toString middleware here); the
 * resource and singleton cases, which tests/resource_routes.hack and the
 * ResourceRegistrar port cover; metadata validation (metadata is typed);
 * and testRegisteringNonApprovedAttributesThrows (each attribute is its
 * own method).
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
