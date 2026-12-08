namespace Hacklar\Test\Laravel\Integration\Routing;

use namespace HH\Lib\Vec;
use type Hacklar\{ControllerActions, MiddlewareReference};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Router;
use type Illuminate\Routing\Controllers\{
    ControllerMiddlewareDefinition,
    HasMiddleware,
    Middleware,
};

/**
 * Port of laravel/framework tests/Integration/Routing/HasMiddlewareTest.php.
 *
 * The controller is registered with ControllerActions::forTypeWithMiddleware,
 * which reads its static middleware(); names are MiddlewareReference
 * aliases.
 */
final class HasMiddlewareTest extends TestCase {
    public function test_has_middleware_is_respected(): void {
        $container = new Container();
        $container->bind<HasMiddlewareTestController>(
            $_ ==> new HasMiddlewareTestController(),
        );
        $actions = ControllerActions::forTypeWithMiddleware<
            HasMiddlewareTestController,
        >(
            $container,
            dict[
                'index' => (
                    HasMiddlewareTestController $controller,
                    Request $request,
                ) ==> $controller->index($request),
                'show' => (
                    HasMiddlewareTestController $controller,
                    Request $request,
                ) ==> $controller->show($request),
            ],
        );
        $router = new Router();
        $names = (Router $_, string $method) ==> Vec\map(
            $router->get('/', $actions->action($method))
                ->controllerMiddleware(),
            $entry ==> $entry is MiddlewareReference ? $entry->name() : '',
        );

        self::assertEquals(vec['all', 'only-index'], $names($router, 'index'));
        self::assertEquals(vec['all', 'except-index'], $names($router, 'show'));
    }
}

final class HasMiddlewareTestController implements HasMiddleware {
    public static function middleware(): vec<ControllerMiddlewareDefinition> {
        return vec[
            new Middleware(MiddlewareReference::alias('all')),
            (new Middleware(MiddlewareReference::alias('only-index')))
                ->only('index'),
            (new Middleware(MiddlewareReference::alias('except-index')))
                ->except('index'),
        ];
    }

    public function index(Request $_request): Awaitable<Response> {
        return async {
            return new Response('index', 200);
        };
    }

    public function show(Request $_request): Awaitable<Response> {
        return async {
            return new Response('show', 200);
        };
    }
}

<<__EntryPoint>>
async function laravel_integration_routing_has_middleware_test(
): Awaitable<void> {
    await (new HasMiddlewareTest())->run();
}
