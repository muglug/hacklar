namespace Hacklar\Test\Laravel\Foundation\Http\Middleware;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\Http\Middleware\ConvertEmptyStringsToNull;
use type Illuminate\Http\{Request, Response};

/**
 * Port of laravel/framework tests/Foundation/Http/Middleware/ConvertEmptyStringsToNullTest.php.
 *
 * Requests are built with their query rather than through Symfony's
 * Request; $request->baz is $request->get('baz'), as Hack has no magic
 * properties. The $next closures return an empty response, as handlers
 * must.
 */
final class ConvertEmptyStringsToNullTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        ConvertEmptyStringsToNull::flushState();
    }

    public async function testConvertsEmptyStringsToNull(): Awaitable<void> {
        $middleware = new ConvertEmptyStringsToNull();
        $request = new Request(
            'GET',
            '/',
            '',
            dict[],
            dict[],
            dict['foo' => 'bar', 'baz' => ''],
        );

        await $middleware->handle($request, async $request ==> {
            self::assertSame('bar', $request->get('foo'));
            self::assertNull($request->get('baz'));
            return new Response('', 200);
        });
    }

    public async function testSkipConvertsEmptyStringsToNull(
    ): Awaitable<void> {
        $middleware = new ConvertEmptyStringsToNull();
        ConvertEmptyStringsToNull::skipWhen(
            $request ==> '' === $request->get('baz'),
        );
        $request = new Request(
            'GET',
            '/',
            '',
            dict[],
            dict[],
            dict['foo' => 'bar', 'baz' => ''],
        );

        await $middleware->handle($request, async $request ==> {
            self::assertSame('bar', $request->get('foo'));
            self::assertSame('', $request->get('baz'));
            return new Response('', 200);
        });
    }
}

<<__EntryPoint>>
async function laravel_foundation_http_middleware_convert_empty_strings_to_null_test(
): Awaitable<void> {
    await (new ConvertEmptyStringsToNullTest())->run();
}
