namespace Hacklar\Test\Laravel\Routing;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Routing\RouteUri;

/**
 * Port of laravel/framework tests/Routing/RouteUriTest.php.
 */
final class RouteUriTest extends TestCase {
    <<DataProvider('uriProvider')>>
    public function testRouteUrisAreProperlyParsed(
        string $uri,
        string $expectedParsedUri,
        dict<string, string> $expectedBindingFields,
    ): void {
        $parsed = RouteUri::parse($uri);
        self::assertSame($expectedParsedUri, $parsed->uri);
        self::assertEquals($expectedBindingFields, $parsed->bindingFields);
    }

    public function uriProvider(): vec<(string, string, dict<string, string>)> {
        return vec[
            tuple('/foo', '/foo', dict[]),
            tuple('/foo/{bar}', '/foo/{bar}', dict[]),
            tuple('/foo/{bar}/baz/{qux}', '/foo/{bar}/baz/{qux}', dict[]),
            tuple('/foo/{bar}/baz/{qux?}', '/foo/{bar}/baz/{qux?}', dict[]),
            tuple('/foo/{bar:slug}', '/foo/{bar}', dict['bar' => 'slug']),
            tuple(
                '/foo/{bar}/baz/{qux:slug}',
                '/foo/{bar}/baz/{qux}',
                dict['qux' => 'slug'],
            ),
            tuple(
                '/foo/{bar}/baz/{qux:slug}',
                '/foo/{bar}/baz/{qux}',
                dict['qux' => 'slug'],
            ),
            tuple(
                '/foo/{bar}/baz/{qux:slug?}',
                '/foo/{bar}/baz/{qux?}',
                dict['qux' => 'slug'],
            ),
            tuple(
                '/foo/{bar}/baz/{qux:slug?}/{test:id?}',
                '/foo/{bar}/baz/{qux?}/{test?}',
                dict['qux' => 'slug', 'test' => 'id'],
            ),
        ];
    }
}

<<__EntryPoint>>
async function laravel_routing_route_uri_test(): Awaitable<void> {
    await (new RouteUriTest())->run();
}
