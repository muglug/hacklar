namespace Hacklar\Test\Laravel\Integration\Routing;

use type HackCompat\{Handler, Middleware};
use type Hacklar\MiddlewareReference;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Router;

/**
 * Port of laravel/framework tests/Integration/Routing/FluentRoutingTest.php.
 *
 * The router dispatches the requests directly. The two middleware classes
 * are middleware closures sharing a Ref instead of a static property, and
 * PHP's variadic middleware('a', 'b') is middleware(vec[a, b]). As in
 * Laravel, a RouteRegistrar's middleware() replaces the previous list, so
 * 'both_before' runs only the second middleware; the shared value the
 * first left from the earlier requests keeps the expected '1_2'.
 */
final class FluentRoutingTest extends TestCase {
    public async function testMiddlewareRunWhenRegisteredAsArrayOrParams(
    ): Awaitable<void> {
        $value = new Ref('');
        $first = fluent_routing_first($value);
        $second = fluent_routing_second($value);
        $controller = async $_ ==> new Response('Hello World', 200);
        $router = new Router();

        $router->middleware(vec[$first, $second])->get('before', $controller);
        $router->get('after', $controller)->middleware(vec[$first, $second]);
        $router->middleware(vec[$first, $second])
            ->get('before_array', $controller);
        $router->get('after_array', $controller)
            ->middleware(vec[$first, $second]);
        $router->middleware($first)
            ->get('before_after', $controller)
            ->middleware(vec[$second]);
        $router->middleware($first)
            ->middleware($second)
            ->get('both_before', $controller);
        $router->get('both_after', $controller)
            ->middleware($first)
            ->middleware($second);

        foreach (
            vec[
                'before',
                'after',
                'before_array',
                'after_array',
                'before_after',
                'both_before',
                'both_after',
                'both_after',
            ] as $path
        ) {
            self::assertSame(
                '1_2',
                (await $router->dispatch(new Request('GET', '/'.$path)))->body,
                $path,
            );
        }
    }

    public async function testEmptyMiddlewareGroupAreHandledGracefully(
    ): Awaitable<void> {
        $router = new Router();
        $router->middlewareGroup('public', vec[]);
        $router->middleware(MiddlewareReference::group('public'))
            ->get('public', async $_ ==> new Response('Hello World', 200));

        self::assertSame(
            'Hello World',
            (await $router->dispatch(new Request('GET', '/public')))->body,
        );
    }
}

function fluent_routing_first(Ref<string> $value): Middleware {
    return (Request $request, Handler $next) ==> {
        $value->value = '1';
        return $next($request);
    };
}

function fluent_routing_second(Ref<string> $value): Middleware {
    return async (Request $_request, Handler $_next) ==>
        new Response($value->value.'_2', 200);
}

<<__EntryPoint>>
async function laravel_integration_routing_fluent_routing_test(
): Awaitable<void> {
    await (new FluentRoutingTest())->run();
}
