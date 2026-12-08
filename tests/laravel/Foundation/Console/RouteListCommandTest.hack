namespace Hacklar\Test\Laravel\Foundation\Console;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Handler;
use type Hacklar\{MiddlewareReference, TerminableMiddleware};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Foundation\Console\{Kernel, RouteListCommand};
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Router;

type RouteListJsonRow = shape(
    'uri' => string,
    'middleware' => vec<string>,
    'path' => ?string,
);

/**
 * Port of laravel/framework tests/Foundation/Console/RouteListCommandTest.php.
 *
 * Middleware is an object, not a class-name string, so the five
 * middleware are classes and an unknown alias cannot be listed: the
 * exampleMiddleware alias maps to RouteListExampleMiddleware. Very
 * verbose output (-vv) lists the resolved classes, sorted by the router's
 * priority (Middleware 5 prepended), so those assertions name the classes.
 * The command runs through a console kernel over its own console
 * application in place of Laravel's Console\Application.
 * Left out: the path assertions and testClosureRouteShowsPathInCli, as
 * the path column needs closure reflection and is always null here (as
 * testControllerRoutePathIsNull expects of controllers).
 */
final class RouteListCommandTest extends TestCase {
    private ?Kernel $kernel = null;

    <<__Override>>
    protected function setUp(): void {
        $router = new Router();
        $m1 = new RouteListMiddleware1();
        $m2 = new RouteListMiddleware2();
        $m3 = new RouteListMiddleware3();
        $m4 = new RouteListMiddleware4();
        $m5 = new RouteListMiddleware5();
        $router
            ->aliasMiddleware(
                'exampleMiddleware',
                new RouteListExampleMiddleware(),
            )
            ->middlewareGroup('web', vec[$m1, $m2, $m5])
            ->middlewareGroup('auth', vec[$m3, $m4]);
        $router->configureMiddlewarePriority(
            vec[$m5, $m1, $m4, $m2, $m3],
            vec[],
            vec[],
        );

        $router->get('/example', async $_ ==> new Response('Hello World'))
            ->middleware(MiddlewareReference::alias('exampleMiddleware'));
        $router->get('/sub-example', async $_ ==> new Response('Hello World'))
            ->domain('sub')
            ->middleware(MiddlewareReference::alias('exampleMiddleware'));
        $router->get('/example-group', async $_ ==> new Response('Hello Group'))
            ->middleware(vec[
                MiddlewareReference::group('web'),
                MiddlewareReference::group('auth'),
            ]);

        $this->kernel = self::kernelFor($router);
    }

    <<__Override>>
    protected function tearDown(): void {
        RouteListCommand::resolveTerminalWidthUsing(null);
    }

    public async function testNoMiddlewareIfNotVerbose(): Awaitable<void> {
        $output = await $this->call(vec[]);

        self::assertStringNotContainsString('exampleMiddleware', $output);
    }

    public async function testSortRouteListAsc(): Awaitable<void> {
        $routes =
            self::routes(await $this->call(vec['--json', '--sort=domain,uri']));

        self::assertCount(3, $routes);
        self::assertSame('example', $routes[0]['uri']);
        self::assertSame('example-group', $routes[1]['uri']);
        self::assertSame('sub-example', $routes[2]['uri']);
    }

    public async function testSortRouteListDesc(): Awaitable<void> {
        $routes = self::routes(
            await $this->call(vec['--json', '--sort=domain,uri', '--reverse']),
        );

        self::assertCount(3, $routes);
        self::assertSame('sub-example', $routes[0]['uri']);
        self::assertSame('example-group', $routes[1]['uri']);
        self::assertSame('example', $routes[2]['uri']);
    }

    public async function testSortRouteListDefault(): Awaitable<void> {
        $routes = self::routes(await $this->call(vec['--json']));

        self::assertCount(3, $routes);
        self::assertSame('example', $routes[0]['uri']);
        self::assertSame('example-group', $routes[1]['uri']);
        self::assertSame('sub-example', $routes[2]['uri']);
    }

    public async function testSortRouteListPrecedence(): Awaitable<void> {
        $routes =
            self::routes(await $this->call(vec['--json', '--sort=definition']));

        self::assertCount(3, $routes);
        self::assertSame('example', $routes[0]['uri']);
        self::assertSame('sub-example', $routes[1]['uri']);
        self::assertSame('example-group', $routes[2]['uri']);
    }

    public async function testMiddlewareGroupsAssignmentInCli(
    ): Awaitable<void> {
        $output = await $this->call(vec['-v']);

        self::assertStringContainsString('exampleMiddleware', $output);
        self::assertStringContainsString('web', $output);
        self::assertStringContainsString('auth', $output);
        self::assertStringNotContainsString('RouteListMiddleware', $output);
    }

    public async function testMiddlewareGroupsExpandInCliIfVeryVerbose(
    ): Awaitable<void> {
        $output = await $this->call(vec['-vv']);

        self::assertStringContainsString('RouteListExampleMiddleware', $output);
        foreach (Vec\range(1, 5) as $i) {
            self::assertStringContainsString('RouteListMiddleware'.$i, $output);
        }
        self::assertStringNotContainsString('web', $output);
        self::assertStringNotContainsString('auth', $output);
    }

    public async function testMiddlewareGroupsAssignmentInJson(
    ): Awaitable<void> {
        $output = await $this->call(vec['--json', '-v']);

        self::assertStringContainsString('exampleMiddleware', $output);
        self::assertStringContainsString('web', $output);
        self::assertStringContainsString('auth', $output);
        self::assertStringNotContainsString('RouteListMiddleware', $output);
    }

    public async function testMiddlewareGroupsExpandInJsonIfVeryVerbose(
    ): Awaitable<void> {
        $output = await $this->call(vec['--json', '-vv']);

        self::assertStringContainsString('RouteListExampleMiddleware', $output);
        foreach (Vec\range(1, 5) as $i) {
            self::assertStringContainsString('RouteListMiddleware'.$i, $output);
        }
        self::assertStringNotContainsString('web', $output);
        self::assertStringNotContainsString('auth', $output);
    }

    public async function testMiddlewareGroupsExpandCorrectlySortedIfVeryVerbose(
    ): Awaitable<void> {
        $routes = self::routes(await $this->call(vec['--json', '-vv']));

        self::assertCount(3, $routes);
        self::assertSame('example', $routes[0]['uri']);
        self::assertEquals(
            vec[RouteListExampleMiddleware::class],
            $routes[0]['middleware'],
        );
        self::assertSame('example-group', $routes[1]['uri']);
        self::assertEquals(
            vec[
                RouteListMiddleware5::class,
                RouteListMiddleware1::class,
                RouteListMiddleware4::class,
                RouteListMiddleware2::class,
                RouteListMiddleware3::class,
            ],
            $routes[1]['middleware'],
        );
        self::assertSame('sub-example', $routes[2]['uri']);
        self::assertEquals(
            vec[RouteListExampleMiddleware::class],
            $routes[2]['middleware'],
        );
    }

    public async function testFilterByMiddleware(): Awaitable<void> {
        $routes = self::routes(
            await $this->call(vec['--json', '-v', '--middleware=auth']),
        );

        self::assertCount(1, $routes);
        self::assertSame('example-group', $routes[0]['uri']);
        self::assertEquals(vec['web', 'auth'], $routes[0]['middleware']);
    }

    public async function testJsonOutputIsEmptyArrayWhenNoRoutesMatch(
    ): Awaitable<void> {
        $output = await $this->call(vec['--json', '--path=missing']);

        self::assertSame('[]', Str\trim($output));
    }

    public async function testJsonOutputIsEmptyArrayWhenApplicationHasNoRoutes(
    ): Awaitable<void> {
        $kernel = self::kernelFor(new Router());
        await $kernel->call('route:list', vec['--json']);

        self::assertSame('[]', Str\trim($kernel->output()));
    }

    public async function testRouteListAlignsRoutesWithMultibyteUris(
    ): Awaitable<void> {
        $router = new Router();
        $router->get('/contact', async $_ ==> new Response('Contact'))
            ->name('contact.en');
        $router
            ->get('/お問い合わせ', async $_ ==> new Response('Contact'))
            ->name('contact.ja');
        $kernel = self::kernelFor($router);

        RouteListCommand::resolveTerminalWidthUsing(() ==> 80);
        await $kernel->call('route:list');
        $lines = Str\split($kernel->output(), "\n");

        $ascii = C\firstx(
            Vec\filter($lines, $line ==> Str\contains($line, 'contact.en')),
        );
        $multibyte = C\firstx(
            Vec\filter($lines, $line ==> Str\contains($line, 'contact.ja')),
        );
        self::assertSame(
            (int)\mb_strwidth($ascii),
            (int)\mb_strwidth($multibyte),
        );
    }

    // Laravel checks a controller route; here every route's path is null.
    public async function testControllerRoutePathIsNull(): Awaitable<void> {
        $routes = self::routes(await $this->call(vec['--json']));

        foreach ($routes as $route) {
            self::assertNull($route['path']);
        }
    }

    private async function call(vec<string> $parameters): Awaitable<string> {
        $kernel = $this->kernel as nonnull;
        await $kernel->call('route:list', $parameters);
        return $kernel->output();
    }

    private static function kernelFor(Router $router): Kernel {
        $artisan = new Artisan();
        (new RouteListCommand($router))->register($artisan);
        return new Kernel(() ==> $artisan);
    }

    private static function routes(string $json): vec<RouteListJsonRow> {
        $decoded = \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS);
        invariant($decoded is vec<_>, 'route:list --json prints a list');
        return Vec\map($decoded, $route ==> {
            $route = $route as dict<_, _>;
            self::assertArrayHasKey('path', $route);
            return shape(
                'uri' => ($route['uri'] ?? null) as string,
                'middleware' => Vec\map(
                    ($route['middleware'] ?? null) as vec<_>,
                    $middleware ==> $middleware as string,
                ),
                'path' => ($route['path'] ?? null) as ?string,
            );
        });
    }
}

abstract class RouteListTestMiddleware implements TerminableMiddleware {
    public async function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        return await $next($request);
    }

    public async function terminate(
        Request $_request,
        Response $_response,
    ): Awaitable<void> {}
}

final class RouteListExampleMiddleware extends RouteListTestMiddleware {}
final class RouteListMiddleware1 extends RouteListTestMiddleware {}
final class RouteListMiddleware2 extends RouteListTestMiddleware {}
final class RouteListMiddleware3 extends RouteListTestMiddleware {}
final class RouteListMiddleware4 extends RouteListTestMiddleware {}
final class RouteListMiddleware5 extends RouteListTestMiddleware {}

<<__EntryPoint>>
async function laravel_foundation_console_route_list_command_test(
): Awaitable<void> {
    await (new RouteListCommandTest())->run();
}
