namespace Hacklar\Test\Laravel\Routing;

use namespace HH\Lib\{C, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\{Handler, MiddlewareEntry};
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\SortedMiddleware;

/**
 * Port of laravel/framework tests/Routing/RoutingSortedMiddlewareTest.php.
 *
 * Middleware is sorted after names resolve to handlers, so each upstream
 * name is a distinct middleware closure here, and results are compared by
 * mapping the closures back to their names. Upstream closures, which are
 * never moved, are closures missing from the priority list.
 * Left out: the 'First:api' and 'First:foo,bar' entries of
 * testMiddlewareCanBeSortedByPriority (they are dropped from the input and
 * expected output) and testItSortsUsingParentsAndContracts — parameters
 * and class names belong to middleware references, which resolve to
 * separate closures before sorting. Left out: the integer priority case of
 * testItDoesNotMoveNonStringValues — middleware is always a handler.
 */
final class RoutingSortedMiddlewareTest extends TestCase {
    private dict<string, MiddlewareEntry> $named = dict[];

    public function testMiddlewareCanBeSortedByPriority(): void {
        $priority = vec['First', 'Second', 'Third'];

        $middleware = vec[
            'Something',
            'Something',
            'Something',
            'Something',
            'Second',
            'Otherthing',
            'Third:foo',
            'Third',
            'Second',
        ];

        $expected = vec[
            'Something',
            'Second',
            'Otherthing',
            'Third:foo',
            'Third',
        ];

        self::assertSame($expected, $this->sort($priority, $middleware));

        self::assertSame(vec[], $this->sort(vec['First'], vec[]));
        self::assertSame(vec['First'], $this->sort(vec['First'], vec['First']));
        self::assertSame(
            vec['First', 'Second'],
            $this->sort(vec['First', 'Second'], vec['Second', 'First']),
        );
    }

    public function testItDoesNotMoveNonStringValues(): void {
        $p = vec['a', 'b'];
        self::assertSame(
            vec['Second', 'closure'],
            $this->sort(vec['First', 'Second'], vec['Second', 'closure']),
        );
        self::assertSame(
            vec['a', 'b', 'closure'],
            $this->sort($p, vec['b', 'closure', 'a']),
        );
        self::assertSame(
            vec['closure2', 'a', 'b', 'closure', 'foo'],
            $this->sort($p, vec['closure2', 'b', 'closure', 'a', 'foo']),
        );
        self::assertSame(
            vec['closure', 'a', 'b', 'closure2', 'foo'],
            $this->sort($p, vec['closure', 'b', 'closure2', 'foo', 'a']),
        );
        self::assertSame(
            vec['a', 'closure', 'b', 'closure2', 'foo'],
            $this->sort($p, vec['a', 'closure', 'b', 'closure2', 'foo']),
        );
        self::assertSame(
            vec['closure', 'closure2', 'foo', 'a'],
            $this->sort($p, vec['closure', 'closure2', 'foo', 'a']),
        );
    }

    // One middleware closure per name, so equal names are the same entry.
    private function middleware(string $name): MiddlewareEntry {
        $existing = $this->named[$name] ?? null;
        if ($existing is nonnull) return $existing;
        $entry = (Request $request, Handler $next): Awaitable<Response> ==>
            $next($request);
        $this->named[$name] = $entry;
        return $entry;
    }

    private function sort(
        vec<string> $priority,
        vec<string> $middleware,
    ): vec<string> {
        $sorted = (
            new SortedMiddleware(
                Vec\map($priority, $name ==> $this->middleware($name)),
                Vec\map($middleware, $name ==> $this->middleware($name)),
            )
        )->all();
        return Vec\map(
            $sorted,
            $entry ==> C\find_key($this->named, $named ==> $named === $entry)
                as nonnull,
        );
    }
}

<<__EntryPoint>>
async function laravel_routing_sorted_middleware_test(): Awaitable<void> {
    await (new RoutingSortedMiddlewareTest())->run();
}
