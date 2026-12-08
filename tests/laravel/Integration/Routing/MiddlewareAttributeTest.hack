namespace Hacklar\Test\Laravel\Integration\Routing;

use namespace HH\Lib\Vec;
use type Hacklar\{ControllerActions, MiddlewareReference};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\{RouteMiddleware, Router};
use type Illuminate\Routing\Attributes\Controllers\Middleware;

/**
 * Port of laravel/framework tests/Integration/Routing/MiddlewareAttributeTest.php.
 *
 * Hack attributes cannot repeat on one class, so the PHP controller's three
 * class attributes sit on the controller and two abstract parents; the
 * parents' attributes come first, which keeps Laravel's declaration
 * order. Attribute arguments are positional (middleware, only, except).
 * The route is registered through ControllerActions rather than a
 * [Controller::class, 'method'] array, and the middleware names are
 * compared as alias names.
 */
final class MiddlewareAttributeTest extends TestCase {
    public function test_attribute_middleware_is_respected(): void {
        $router = new Router();
        $actions = middleware_attribute_actions();

        $route = $router->get('/', $actions->action('index'));
        self::assertEquals(
            vec['all', 'only-index', 'also-index'],
            middleware_attribute_names($route->controllerMiddleware()),
        );

        $route = $router->get('/', $actions->action('show'));
        self::assertEquals(
            vec['all', 'except-index'],
            middleware_attribute_names($route->controllerMiddleware()),
        );
    }
}

function middleware_attribute_names(
    vec<RouteMiddleware> $middleware,
): vec<string> {
    return Vec\map(
        $middleware,
        $entry ==> $entry is MiddlewareReference ? $entry->name() : 'closure',
    );
}

function middleware_attribute_actions(): ControllerActions {
    $container = new Container();
    $container->bind<MiddlewareAttributeController>(
        $_ ==> new MiddlewareAttributeController(),
    );
    return ControllerActions::forType<MiddlewareAttributeController>(
        $container,
        dict[
            'index' => (
                MiddlewareAttributeController $controller,
                Request $request,
            ) ==> $controller->index($request),
            'show' => (
                MiddlewareAttributeController $controller,
                Request $request,
            ) ==> $controller->show($request),
        ],
    );
}

<<Middleware('all')>>
abstract class MiddlewareAttributeGrandparentController {}

<<Middleware('only-index', vec['index'])>>
abstract class MiddlewareAttributeParentController
    extends MiddlewareAttributeGrandparentController {}

<<Middleware('except-index', null, vec['index'])>>
final class MiddlewareAttributeController
    extends MiddlewareAttributeParentController {
    <<Middleware('also-index')>>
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
async function laravel_integration_routing_middleware_attribute_test(
): Awaitable<void> {
    await (new MiddlewareAttributeTest())->run();
}
