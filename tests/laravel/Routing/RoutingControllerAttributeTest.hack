namespace Hacklar\Test\Laravel\Routing;

use namespace HH\Lib\Vec;
use type Hacklar\{ControllerActions, MiddlewareReference};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\{Controller as RoutingController, Route};
use type Illuminate\Routing\Attributes\Controllers\Middleware;
use type Illuminate\Routing\Controllers\{
    ControllerMiddlewareDefinition,
    HasMiddleware,
};

/**
 * Port of laravel/framework tests/Routing/RoutingControllerAttributeTest.php.
 *
 * Routes take a ControllerActions action instead of a 'Controller@index'
 * string, and the container that makes the controller is passed to
 * ControllerActions rather than set on the route. Hack attributes cannot
 * repeat, so the two Middleware attributes of
 * BaseMiddlewareDeclarationOrderController are one attribute with a list.
 * Middleware names are compared as alias names.
 */
final class RoutingControllerAttributeTest extends TestCase {
    public function testControllerMiddlewareAttributesAreInherited(): void {
        $container = new Container();
        $container->bind<InheritMiddlewareController>(
            $_ ==> new InheritMiddlewareController(),
        );
        $route = self::route(
            ControllerActions::forType<InheritMiddlewareController>(
                $container,
                dict[
                    'index' => (InheritMiddlewareController $c, Request $r) ==>
                        $c->index($r),
                ],
            ),
        );
        self::assertEquals(
            vec['auth', 'log'],
            self::names($route->gatherMiddleware()),
        );
    }

    public function testControllerMiddlewareAttributesAreInheritedInDeclarationOrder(
    ): void {
        $container = new Container();
        $container->bind<InheritMiddlewareDeclarationOrderController>(
            $_ ==> new InheritMiddlewareDeclarationOrderController(),
        );
        $route = self::route(
            ControllerActions::forType<
                InheritMiddlewareDeclarationOrderController,
            >(
                $container,
                dict[
                    'index' => (
                        InheritMiddlewareDeclarationOrderController $c,
                        Request $r,
                    ) ==> $c->index($r),
                ],
            ),
        );
        self::assertEquals(
            vec['middleware1', 'middleware2', 'middleware3'],
            self::names($route->gatherMiddleware()),
        );
    }

    public function testControllerMiddlewareMergesWithAttributeMiddleware(
    ): void {
        $container = new Container();
        $container->bind<StaticMiddlewareController>(
            $_ ==> new StaticMiddlewareController(),
        );
        $route = self::route(
            ControllerActions::forTypeWithMiddleware<
                StaticMiddlewareController,
            >(
                $container,
                dict[
                    'index' => (StaticMiddlewareController $c, Request $r) ==>
                        $c->index($r),
                ],
            ),
        );
        self::assertEquals(
            vec[
                'static-middleware',
                'attribute-middleware-1',
                'attribute-middleware-2',
            ],
            self::names($route->gatherMiddleware()),
        );

        $container->bind<DynamicMiddlewareController>(
            $_ ==> new DynamicMiddlewareController(),
        );
        $route = self::route(
            ControllerActions::forType<DynamicMiddlewareController>(
                $container,
                dict[
                    'index' => (DynamicMiddlewareController $c, Request $r) ==>
                        $c->index($r),
                ],
            ),
        );
        self::assertEquals(
            vec[
                'dynamic-middleware',
                'attribute-middleware-1',
                'attribute-middleware-2',
            ],
            self::names($route->gatherMiddleware()),
        );
    }

    private static function route(ControllerActions $actions): Route {
        return new Route(
            vec[\Hacklar\Method::GET],
            'foo',
            $actions->action('index'),
        );
    }

    private static function names(
        vec<\Illuminate\Routing\RouteMiddleware> $middleware,
    ): vec<string> {
        return Vec\map(
            $middleware,
            $entry ==> $entry is MiddlewareReference ? $entry->name() : '',
        );
    }
}

<<Middleware('auth')>>
abstract class BaseMiddlewareController extends RoutingController {}

<<Middleware('log')>>
final class InheritMiddlewareController extends BaseMiddlewareController {
    public function index(Request $_request): Awaitable<Response> {
        return async {
            return new Response('index', 200);
        };
    }
}

<<Middleware(vec['middleware1', 'middleware2'])>>
abstract class BaseMiddlewareDeclarationOrderController
    extends RoutingController {}

<<Middleware('middleware3')>>
final class InheritMiddlewareDeclarationOrderController
    extends BaseMiddlewareDeclarationOrderController {
    public function index(Request $_request): Awaitable<Response> {
        return async {
            return new Response('index', 200);
        };
    }
}

<<Middleware('attribute-middleware-1')>>
final class StaticMiddlewareController implements HasMiddleware {
    public static function middleware(): vec<ControllerMiddlewareDefinition> {
        return vec[MiddlewareReference::alias('static-middleware')];
    }

    <<Middleware('attribute-middleware-2')>>
    public function index(Request $_request): Awaitable<Response> {
        return async {
            return new Response('index', 200);
        };
    }
}

<<Middleware('attribute-middleware-1')>>
final class DynamicMiddlewareController extends RoutingController {
    public function __construct() {
        $this->middleware(MiddlewareReference::alias('dynamic-middleware'));
    }

    <<Middleware('attribute-middleware-2')>>
    public function index(Request $_request): Awaitable<Response> {
        return async {
            return new Response('index', 200);
        };
    }
}

<<__EntryPoint>>
async function laravel_routing_controller_attribute_test(): Awaitable<void> {
    await (new RoutingControllerAttributeTest())->run();
}
