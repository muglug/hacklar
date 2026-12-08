namespace Hacklar\Test\Laravel\Integration\Routing;

use namespace HH\Lib\Vec;
use type Hacklar\{ControllerActions, MiddlewareReference};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\{RouteMiddleware, Router};
use type Illuminate\Routing\Attributes\Controllers\WithoutMiddleware;

/**
 * Port of laravel/framework tests/Integration/Routing/WithoutMiddlewareAttributeTest.php.
 *
 * As in MiddlewareAttributeTest, the PHP controller's three class
 * attributes sit on the controller and two abstract parents, since Hack
 * attributes cannot repeat; the child controller inherits all three.
 */
final class WithoutMiddlewareAttributeTest extends TestCase {
    public function test_attribute_without_middleware_is_respected(): void {
        $router = new Router();
        $actions = without_middleware_attribute_actions<
            WithoutMiddlewareAttributeController,
        >(() ==> new WithoutMiddlewareAttributeController());

        $route = $router->get('/', $actions->action('index'));
        self::assertEquals(
            vec['all', 'only-index', 'also-index'],
            without_middleware_attribute_names($route->excludedMiddleware()),
        );

        $route = $router->get('/', $actions->action('show'))
            ->withoutMiddleware(MiddlewareReference::alias('merged'));
        self::assertEquals(
            vec['merged', 'all', 'except-index'],
            without_middleware_attribute_names($route->excludedMiddleware()),
        );

        $child = without_middleware_attribute_actions<
            ChildWithoutMiddlewareAttributeController,
        >(() ==> new ChildWithoutMiddlewareAttributeController());

        $route = $router->get('/', $child->action('index'));
        self::assertEquals(
            vec['all', 'only-index', 'also-index'],
            without_middleware_attribute_names($route->excludedMiddleware()),
        );

        $route = $router->get('/', $child->action('show'))
            ->withoutMiddleware(MiddlewareReference::alias('merged'));
        self::assertEquals(
            vec['merged', 'all', 'except-index'],
            without_middleware_attribute_names($route->excludedMiddleware()),
        );
    }
}

function without_middleware_attribute_names(
    vec<RouteMiddleware> $middleware,
): vec<string> {
    return Vec\map(
        $middleware,
        $entry ==> $entry is MiddlewareReference ? $entry->name() : 'closure',
    );
}

function without_middleware_attribute_actions<
    <<__Enforceable>> reify T as WithoutMiddlewareAttributeController,
>((function(): T) $make): ControllerActions {
    $container = new Container();
    $container->bind<T>($_ ==> $make());
    return ControllerActions::forType<T>(
        $container,
        dict[
            'index' => (T $controller, Request $request) ==>
                $controller->index($request),
            'show' => (T $controller, Request $request) ==>
                $controller->show($request),
        ],
    );
}

<<WithoutMiddleware('all')>>
abstract class WithoutMiddlewareAttributeGrandparentController {}

<<WithoutMiddleware('only-index', vec['index'])>>
abstract class WithoutMiddlewareAttributeParentController
    extends WithoutMiddlewareAttributeGrandparentController {}

<<
    WithoutMiddleware('except-index', null, vec['index']),
    __Sealed(ChildWithoutMiddlewareAttributeController::class),
>>
class WithoutMiddlewareAttributeController
    extends WithoutMiddlewareAttributeParentController {
    <<WithoutMiddleware('also-index')>>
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

final class ChildWithoutMiddlewareAttributeController
    extends WithoutMiddlewareAttributeController {}

<<__EntryPoint>>
async function laravel_integration_routing_without_middleware_attribute_test(
): Awaitable<void> {
    await (new WithoutMiddlewareAttributeTest())->run();
}
