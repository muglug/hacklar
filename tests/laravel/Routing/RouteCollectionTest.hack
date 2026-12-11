namespace Hacklar\Test\Laravel\Routing;

use type Hacklar\HttpError;
use type Hacklar\Method;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\{Route, RouteCollection};

/**
 * Port of laravel/framework tests/Routing/RouteCollectionTest.php.
 *
 * Routes are built from a method list, a URI and a handler, and named with
 * name(); the controller strings of the PHP test become handlers, since
 * the collection never calls them. get($method) returns a list, so the
 * keyed lookups use getRoutesByMethod(). NotFoundHttpException and
 * MethodNotAllowedHttpException are HttpError with status 404 and 405.
 *
 * Left out:
 * - testRouteCollectionCanRetrieveByAction: getAction() is the handler, not
 *   an action array.
 * - testRouteCollectionCanRefreshNameLookups: getByName() also finds a
 *   name given after add() without a refresh.
 * - The getByAction() half of testRouteCollectionCleansUpOverwrittenRoutes:
 *   action lookups search the registered routes, so an overwritten route's
 *   action is not found before a refresh either.
 * - testRouteCollectionDontMatchNonMatchingDoubleSlashes: the Hack request
 *   path is normalized before matching.
 * - testCannotCacheDuplicateRouteNames, testToSymfonyRouteCollection and
 *   the CompiledRouteCollection cases: route caching through Symfony's
 *   compiled matcher is not ported (testCompiledRouteCollectionPreservesRouteMetadata,
 *   testCompiledRouteCollectionGetReturnsAllRoutesWhenMethodIsNull,
 *   testCompiledRouteCollectionCanRetrieveByMethod,
 *   testCompiledRouteCollectionCanRetrieveByAction,
 *   testCompiledRouteCollectionActionLookupPrefersFirstRegisteredRoute,
 *   testCompiledRouteCollectionCanGetRoutesByMethod,
 *   testCompiledRouteCollectionDynamicallyAddedRouteOverridesCachedRouteForSameUri,
 *   testCompiledRouteCollectionRequestMethodNotAllowed,
 *   testCompiledRouteCollectionThrowsNotFoundForUnmatchedPath).
 */
final class RouteCollectionTest extends TestCase {
    <<__LateInit>> private RouteCollection $routeCollection;

    <<__Override>>
    protected function setUp(): void {
        $this->routeCollection = new RouteCollection();
    }

    public function testRouteCollectionCanAddRoute(): void {
        $this->routeCollection
            ->add(self::route(Method::GET, 'foo')->name('foo_index'));
        self::assertCount(1, $this->routeCollection);
    }

    public function testRouteCollectionAddReturnsTheRoute(): void {
        $inputRoute = self::route(Method::GET, 'foo')->name('foo_index');
        $outputRoute = $this->routeCollection->add($inputRoute);
        self::assertSame($inputRoute, $outputRoute);
    }

    public function testRouteCollectionCanRetrieveByName(): void {
        $routeIndex = self::route(Method::GET, 'foo/index')->name('route_name');
        $this->routeCollection->add($routeIndex);

        self::assertSame('route_name', $routeIndex->getName());
        self::assertSame(
            'route_name',
            $this->routeCollection->getByName('route_name')?->getName(),
        );
        self::assertSame(
            $routeIndex,
            $this->routeCollection->getByName('route_name'),
        );
    }

    public function testRouteCollectionCanRetrieveByMethod(): void {
        $routeIndex = self::route(Method::GET, 'foo/index')->name('route_name');
        $this->routeCollection->add($routeIndex);

        self::assertCount(1, $this->routeCollection->get('GET'));
        self::assertCount(0, $this->routeCollection->get('GET.foo/index'));
        self::assertSame(
            $routeIndex,
            $this->routeCollection->getRoutesByMethod()['GET']['foo/index'] ??
                null,
        );

        $this->routeCollection
            ->add(self::route(Method::GET, 'bar/show')->name('bar_show'));
        self::assertCount(2, $this->routeCollection->get('GET'));
    }

    public function testRouteCollectionCanGetIterator(): void {
        $this->routeCollection
            ->add(self::route(Method::GET, 'foo/index')->name('foo_index'));
        $count = 0;
        foreach ($this->routeCollection as $_route)
            $count++;
        self::assertSame(1, $count);
    }

    public function testRouteCollectionCanGetIteratorWhenEmpty(): void {
        self::assertCount(0, $this->routeCollection);
        $count = 0;
        foreach ($this->routeCollection as $_route)
            $count++;
        self::assertSame(0, $count);
    }

    public function testRouteCollectionCanGetIteratorWhenRouteAreAdded(): void {
        $this->routeCollection
            ->add(self::route(Method::GET, 'foo/index')->name('foo_index'));
        self::assertCount(1, $this->routeCollection);

        $this->routeCollection
            ->add(self::route(Method::GET, 'bar/show')->name('bar_show'));
        self::assertCount(2, $this->routeCollection);
    }

    public function testRouteCollectionCanHandleSameRoute(): void {
        $routeIndex = self::route(Method::GET, 'foo/index')->name('foo_index');

        $this->routeCollection->add($routeIndex);
        self::assertCount(1, $this->routeCollection);

        // Add exactly the same route
        $this->routeCollection->add($routeIndex);
        self::assertCount(1, $this->routeCollection);

        // Add a non-existing route
        $this->routeCollection
            ->add(self::route(Method::GET, 'bar/show')->name('bar_show'));
        self::assertCount(2, $this->routeCollection);
    }

    public function testRouteCollectionCanGetAllRoutes(): void {
        $routeIndex = self::route(Method::GET, 'foo/index')->name('foo_index');
        $routeShow = self::route(Method::GET, 'foo/show')->name('foo_show');
        $routeNew = self::route(Method::POST, 'bar')->name('bar_create');
        $this->routeCollection->add($routeIndex);
        $this->routeCollection->add($routeShow);
        $this->routeCollection->add($routeNew);

        self::assertSame(
            vec[$routeIndex, $routeShow, $routeNew],
            $this->routeCollection->getRoutes(),
        );
    }

    public function testRouteCollectionCanGetRoutesByName(): void {
        $routesByName = dict[
            'foo_index' => self::route(Method::GET, 'foo/index')
                ->name('foo_index'),
            'foo_show' =>
                self::route(Method::GET, 'foo/show')->name('foo_show'),
            'bar_create' =>
                self::route(Method::POST, 'bar')->name('bar_create'),
        ];

        $this->routeCollection->add($routesByName['foo_index']);
        $this->routeCollection->add($routesByName['foo_show']);
        $this->routeCollection->add($routesByName['bar_create']);

        self::assertSame(
            $routesByName,
            $this->routeCollection->getRoutesByName(),
        );
    }

    public function testRouteCollectionCanGetRoutesByMethod(): void {
        $routes = dict[
            'foo_index' => self::route(Method::GET, 'foo/index')
                ->name('foo_index'),
            'foo_show' =>
                self::route(Method::GET, 'foo/show')->name('foo_show'),
            'bar_create' =>
                self::route(Method::POST, 'bar')->name('bar_create'),
        ];

        $this->routeCollection->add($routes['foo_index']);
        $this->routeCollection->add($routes['foo_show']);
        $this->routeCollection->add($routes['bar_create']);

        self::assertSame(
            dict[
                'GET' => dict[
                    'foo/index' => $routes['foo_index'],
                    'foo/show' => $routes['foo_show'],
                ],
                'HEAD' => dict[
                    'foo/index' => $routes['foo_index'],
                    'foo/show' => $routes['foo_show'],
                ],
                'POST' => dict[
                    'bar' => $routes['bar_create'],
                ],
            ],
            $this->routeCollection->getRoutesByMethod(),
        );
    }

    public function testRouteCollectionCleansUpOverwrittenRoutes(): void {
        // Create two routes with the same path and method.
        $routeA = self::route(Method::GET, 'product')->name('routeA');
        $routeB = self::route(Method::GET, 'product')
            ->name('overwrittenRouteA');

        $this->routeCollection->add($routeA);
        $this->routeCollection->add($routeB);

        // Check if the lookups of $routeA and $routeB are there.
        self::assertSame($routeA, $this->routeCollection->getByName('routeA'));
        self::assertSame(
            $routeB,
            $this->routeCollection->getByName('overwrittenRouteA'),
        );

        // Rebuild the lookup arrays.
        $this->routeCollection->refreshNameLookups();
        $this->routeCollection->refreshActionLookups();

        // The lookups of $routeA should not be there anymore, because they are no longer valid.
        self::assertNull($this->routeCollection->getByName('routeA'));

        // The lookups of $routeB are still there.
        self::assertSame(
            $routeB,
            $this->routeCollection->getByName('overwrittenRouteA'),
        );
    }

    public function testRouteCollectionRequestMethodNotAllowed(): void {
        $this->routeCollection
            ->add(self::route(Method::GET, 'users')->name('users'));

        try {
            $this->routeCollection->match(new Request('POST', '/users'));
            self::fail('Expected a 405 HttpError.');
        } catch (HttpError $e) {
            self::assertSame(405, $e->status);
            self::assertSame(
                'The POST method is not supported for route users. Supported methods: GET, HEAD.',
                $e->getMessage(),
            );
            self::assertSame('GET, HEAD', $e->headers['Allow'] ?? null);
        }
    }

    public function testRouteCollectionThrowsNotFoundForUnmatchedPath(): void {
        $this->routeCollection
            ->add(self::route(Method::GET, 'users')->name('users'));

        try {
            $this->routeCollection
                ->match(new Request('GET', '/this-path-does-not-exist'));
            self::fail('Expected a 404 HttpError.');
        } catch (HttpError $e) {
            self::assertSame(404, $e->status);
        }
    }

    public function testHasNameRouteMethod(): void {
        $this->routeCollection
            ->add(self::route(Method::GET, 'users')->name('users'));
        $this->routeCollection
            ->add(self::route(Method::GET, 'posts/{post}')->name('posts'));
        $this->routeCollection->add(self::route(Method::GET, 'books/{book}'));

        self::assertTrue($this->routeCollection->hasNamedRoute('users'));
        self::assertTrue($this->routeCollection->hasNamedRoute('posts'));
        self::assertFalse($this->routeCollection->hasNamedRoute('article'));
        self::assertFalse($this->routeCollection->hasNamedRoute('books'));
    }

    public function testOverlappingRoutesMatchesFirstRoute(): void {
        $this->routeCollection->add(
            self::route(Method::GET, 'users/{id}/{other}')->name('first'),
        );
        $this->routeCollection
            ->add(self::route(Method::GET, 'users/{id}/show')->name('second'));

        $request = new Request('GET', '/users/1/show');

        self::assertCount(2, $this->routeCollection->getRoutes());
        self::assertSame(
            'first',
            $this->routeCollection->match($request)->getName(),
        );
    }

    public function testPrependsRoutesWithDomain(): void {
        $noDomainGet1 = self::route(Method::GET, 'no-domain-get1');
        $fooDomainGet1 = self::route(Method::GET, 'foo-domain-get1')
            ->domain('foo.test');
        $barDomainGet1 = self::route(Method::GET, 'bar-domain-get1')
            ->domain('bar.test');
        $noDomainGet2 = self::route(Method::GET, 'no-domain-get2');
        $fooDomainGet2 = self::route(Method::GET, 'foo-domain-get2')
            ->domain('foo.test');
        $barDomainGet2 = self::route(Method::GET, 'bar-domain-get2')
            ->domain('bar.test');
        foreach (
            vec[
                $noDomainGet1,
                $fooDomainGet1,
                $barDomainGet1,
                $noDomainGet2,
                $fooDomainGet2,
                $barDomainGet2,
            ] as $route
        )
            $this->routeCollection->add($route);

        self::assertSame(
            vec[
                $fooDomainGet1,
                $barDomainGet1,
                $fooDomainGet2,
                $barDomainGet2,
                $noDomainGet1,
                $noDomainGet2,
            ],
            $this->routeCollection->getRoutes(),
        );

        $byUri = dict[
            'foo.testfoo-domain-get1' => $fooDomainGet1,
            'bar.testbar-domain-get1' => $barDomainGet1,
            'foo.testfoo-domain-get2' => $fooDomainGet2,
            'bar.testbar-domain-get2' => $barDomainGet2,
            'no-domain-get1' => $noDomainGet1,
            'no-domain-get2' => $noDomainGet2,
        ];
        self::assertSame(
            dict['GET' => $byUri, 'HEAD' => $byUri],
            $this->routeCollection->getRoutesByMethod(),
        );
    }

    public function testDomainRoutesAreMatchedBeforeNonDomainRoutes(): void {
        $this->routeCollection
            ->add(self::route(Method::GET, 'users')->name('no-domain'));
        $this->routeCollection->add(
            self::route(Method::GET, 'users')
                ->domain('api.test')
                ->name('with-domain'),
        );

        $request = Request::create('http://api.test/users', 'GET');

        self::assertSame(
            'with-domain',
            $this->routeCollection->match($request)->getName(),
        );
    }

    private static function route(Method $method, string $uri): Route {
        return
            new Route(vec[$method], $uri, async $_ ==> new Response('', 200));
    }
}

<<__EntryPoint>>
async function laravel_route_collection_test(): Awaitable<void> {
    await (new RouteCollectionTest())->run();
}
