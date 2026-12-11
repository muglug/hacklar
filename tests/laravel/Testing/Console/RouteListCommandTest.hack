namespace Hacklar\Test\Laravel\Testing\Console;

use namespace HH\Lib\Str;
use type Hacklar\ControllerActions;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Container\Container;
use type Illuminate\Foundation\Console\{Kernel, RouteListCommand};
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\{Controller, Router};

/**
 * Port of laravel/framework tests/Testing/Console/RouteListCommandTest.php.
 *
 * The command runs through a console kernel over its own console
 * application, as in tests/laravel/Foundation/Console. Controller routes
 * are registered through ControllerActions; the invokable controller's
 * action is its invoke() method. Laravel's 'web' middleware is the group
 * reference here.
 *
 * Left out:
 * - the closure file:line assertions of testDisplayRoutesForCli,
 *   testDisplayRoutesForCliInVerboseMode and testRouteCanBeFilteredByName,
 *   and testClosurePathIsDisplayedInVerboseMode,
 *   testClosurePathIsDisplayedInNonVerboseMode and
 *   testClosurePathIsIncludedInJsonOutput (the path column needs closure
 *   reflection and is always null).
 * - testDisplayRoutesExceptVendor (--except-vendor depends on the path).
 */
final class RouteListCommandTest extends TestCase {
    private Router $router;

    public function __construct() {
        $this->router = new Router();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->router = new Router();
        RouteListCommand::resolveTerminalWidthUsing(() ==> 70);
    }

    <<__Override>>
    protected function tearDown(): void {
        RouteListCommand::resolveTerminalWidthUsing(null);
    }

    public async function testDisplayRoutesForCli(): Awaitable<void> {
        RouteListCommand::resolveTerminalWidthUsing(() ==> 200);
        $actions = self::actions();

        $this->router->get('/', self::closure());
        $this->router->get('closure', self::closure());
        $this->router
            ->get('controller-method/{user}', $actions->action('show'));
        $this->router->post('controller-invokable', $actions->action('invoke'));
        $this->router
            ->domain('{account}.example.com')
            ->group($router ==> {
                $router->get('/', self::closure());
                $router->get('user/{id}', self::closure())
                    ->name('user.show');
            });

        $output = await $this->call(vec[]);

        self::assertStringContainsString('GET|HEAD', $output);
        self::assertStringContainsString('closure', $output);
        self::assertStringContainsString('controller-invokable', $output);
        self::assertStringContainsString('controller-method/{user}', $output);
        self::assertStringContainsString('Showing [6] routes', $output);
    }

    public async function testDisplayRoutesForCliInVerboseMode(
    ): Awaitable<void> {
        RouteListCommand::resolveTerminalWidthUsing(() ==> 200);
        $actions = self::actions();

        $this->router->get('closure', self::closure());
        $this->router
            ->get('controller-method/{user}', $actions->action('show'));
        $this->router->post('controller-invokable', $actions->action('invoke'));
        $this->router
            ->domain('{account}.example.com')
            ->group($router ==> {
                $router->get('user/{id}', self::closure())
                    ->name('user.show')
                    ->middleware(\Hacklar\MiddlewareReference::group('web'));
            });

        $output = await $this->call(vec['-v']);

        self::assertStringContainsString('closure', $output);
        self::assertStringContainsString('controller-invokable', $output);
        self::assertStringContainsString('FooController@show', $output);
        self::assertStringContainsString('user.show', $output);
        self::assertStringContainsString('web', $output);
        self::assertStringContainsString('Showing [4] routes', $output);
    }

    public async function testRouteCanBeFilteredByName(): Awaitable<void> {
        RouteListCommand::resolveTerminalWidthUsing(() ==> 200);

        $this->router->get('/', self::closure());
        $this->router->get('/foo', self::closure())->name('foo.show');

        $output = await $this->call(vec['--name=foo']);

        self::assertStringContainsString('foo', $output);
        self::assertStringContainsString('foo.show', $output);
        self::assertStringContainsString('Showing [1] routes', $output);
    }

    public async function testRouteCanBeFilteredByAction(): Awaitable<void> {
        // Laravel's 82 columns, plus the four characters this namespace
        // is longer than Illuminate\Tests\Testing\Console.
        RouteListCommand::resolveTerminalWidthUsing(() ==> 86);

        $this->router->get('/', self::closure());
        $this->router->get('foo/{user}', self::actions()->action('show'));

        $output = await $this->call(vec['--action=FooController']);

        self::assertSame(
            vec[
                '',
                '  GET|HEAD       foo/{user} '.nameof FooController.'@show',
                '',
                Str\repeat(' ', 66).'Showing [1] routes',
            ],
            Str\split(Str\trim_right($output, "\n"), "\n"),
        );
    }

    public async function testControllerRouteHasNullPathInJsonOutput(
    ): Awaitable<void> {
        $this->router
            ->get('controller-method/{user}', self::actions()->action('show'));

        $output = await $this->call(vec['--json']);

        self::assertStringContainsString('"path":null', $output);
    }

    public async function testDisplayRoutesWithBindingFieldsAsJson(
    ): Awaitable<void> {
        $this->router
            ->get('users/{user:name}/posts/{post:slug}', self::closure());

        $output = await $this->call(vec['--json']);

        self::assertStringContainsString(
            'users\/{user:name}\/posts\/{post:slug}',
            $output,
        );
    }

    private async function call(vec<string> $parameters): Awaitable<string> {
        $artisan = new Artisan();
        (new RouteListCommand($this->router))->register($artisan);
        $kernel = new Kernel(() ==> $artisan);
        $status = await $kernel->call('route:list', $parameters);
        self::assertSame(0, $status);
        return $kernel->output();
    }

    private static function closure(): (function(
        Request,
    ): Awaitable<Response>) {
        return async $_ ==> new Response('');
    }

    private static function actions(): ControllerActions {
        $container = new Container();
        $container->bind<FooController>($_ ==> new FooController());
        return ControllerActions::forType<FooController>(
            $container,
            dict[
                'show' => async (FooController $controller, Request $_) ==>
                    $controller->show(),
                'invoke' => async (FooController $controller, Request $_) ==>
                    $controller->invoke(),
            ],
        );
    }
}

final class FooController extends Controller {
    public function show(): Response {
        return new Response('');
    }

    public function invoke(): Response {
        return new Response('');
    }
}

<<__EntryPoint>>
async function laravel_testing_console_route_list_command_test(
): Awaitable<void> {
    await (new RouteListCommandTest())->run();
}
