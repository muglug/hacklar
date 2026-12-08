namespace Hacklar\Test\Laravel\Integration\Routing;

use namespace HH\Lib\Vec;
use type Hacklar\{ControllerActions, MiddlewareReference};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Router;
use type Illuminate\Routing\Attributes\Controllers\Authorize;

/**
 * Port of laravel/framework tests/Integration/Routing/AuthorizeMiddlewareAttributeTest.php.
 *
 * Laravel's attribute builds the middleware string
 * 'Illuminate\Auth\Middleware\Authorize:ability,models'; the Hack
 * Authorize middleware is an instance over a typed gate, so the attribute
 * names the alias 'can:ability,models', which the application registers.
 * As with Middleware, one Authorize attribute per declaration, so the
 * class attributes are spread over the controller and two parents.
 */
final class AuthorizeMiddlewareAttributeTest extends TestCase {
    public function test_attribute_is_respected(): void {
        $container = new Container();
        $container->bind<AuthorizeMiddlewareAttributeController>(
            $_ ==> new AuthorizeMiddlewareAttributeController(),
        );
        $actions =
            ControllerActions::forType<AuthorizeMiddlewareAttributeController>(
                $container,
                dict[
                    'index' => (
                        AuthorizeMiddlewareAttributeController $controller,
                        Request $request,
                    ) ==> $controller->index($request),
                    'show' => (
                        AuthorizeMiddlewareAttributeController $controller,
                        Request $request,
                    ) ==> $controller->show($request),
                ],
            );
        $router = new Router();
        $names = (string $method) ==> Vec\map(
            $router->get('/', $actions->action($method))
                ->controllerMiddleware(),
            $entry ==> $entry is MiddlewareReference ? $entry->name() : '',
        );

        self::assertEquals(
            vec['can:all', 'can:only-index,a', 'can:also-index'],
            $names('index'),
        );
        self::assertEquals(
            vec['can:all', 'can:except-index,a,b'],
            $names('show'),
        );
    }
}

<<Authorize('all')>>
abstract class AuthorizeMiddlewareAttributeGrandparentController {}

<<Authorize('only-index', 'a', vec['index'])>>
abstract class AuthorizeMiddlewareAttributeParentController
    extends AuthorizeMiddlewareAttributeGrandparentController {}

<<Authorize('except-index', vec['a', 'b'], null, vec['index'])>>
final class AuthorizeMiddlewareAttributeController
    extends AuthorizeMiddlewareAttributeParentController {
    <<Authorize('also-index')>>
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
async function laravel_integration_routing_authorize_middleware_attribute_test(
): Awaitable<void> {
    await (new AuthorizeMiddlewareAttributeTest())->run();
}
