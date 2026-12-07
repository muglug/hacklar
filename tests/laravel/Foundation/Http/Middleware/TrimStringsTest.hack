namespace Hacklar\Test\Laravel\Foundation\Http\Middleware;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\Http\Middleware\TrimStrings;
use type Illuminate\Http\{Request, Response};

/**
 * Port of laravel/framework tests/Foundation/Http/Middleware/TrimStringsTest.php.
 *
 * Requests are built with their query rather than through Symfony's
 * Request, and the anonymous TrimStrings subclass is a named one, as Hack
 * has no anonymous classes. The $next closures return an empty response,
 * as handlers must.
 */
final class TrimStringsTest extends TestCase {
    public async function testNonStringValuesDoNotCheckExclusions(
    ): Awaitable<void> {
        $middleware = new TrimStringsFailingOnSkipCheck();

        $data = dict[
            'values' => vec[vec[0], vec[false], vec[null], vec[1.5], vec[]],
        ];

        await $middleware->handle(
            self::request($data),
            async $request ==> {
                self::assertSame($data, $request->query);
                return new Response(200, '');
            },
        );
    }

    public async function testTrimStringsIgnoringExceptAttribute(
    ): Awaitable<void> {
        $middleware = new TrimStringsWithExceptAttribute();
        $request = self::request(dict[
            'abc' => '  123  ',
            'xyz' => '  456  ',
            'foo' => '  789  ',
            'bar' => '  010  ',
        ]);

        await $middleware->handle($request, async $request ==> {
            self::assertSame('123', $request->get('abc'));
            self::assertSame('456', $request->get('xyz'));
            self::assertSame('  789  ', $request->get('foo'));
            self::assertSame('  010  ', $request->get('bar'));
            return new Response(200, '');
        });
    }

    public async function testTrimStringsNBSP(): Awaitable<void> {
        $middleware = new TrimStrings();
        $request = self::request(dict[
            'abc' => "\u{00A0}\u{00A0} 123 \u{00A0}\u{00A0}",
            'zwnbsp' => "\u{FEFF}  ha  \u{FEFF}\u{FEFF}",
            'xyz' => 'だ',
            'foo' => 'ム',
            'bar' => "\u{00A0}\u{00A0} だ \u{00A0}\u{00A0}",
            'baz' => "\u{00A0}\u{00A0} ム \u{00A0}\u{00A0}",
            'binary' => " \xE9  ",
        ]);

        await $middleware->handle($request, async $request ==> {
            self::assertSame('123', $request->get('abc'));
            self::assertSame('ha', $request->get('zwnbsp'));
            self::assertSame('だ', $request->get('xyz'));
            self::assertSame('ム', $request->get('foo'));
            self::assertSame('だ', $request->get('bar'));
            self::assertSame('ム', $request->get('baz'));
            self::assertSame("\xE9", $request->get('binary'));
            return new Response(200, '');
        });
    }

    private static function request(dict<arraykey, mixed> $query): Request {
        return new Request('GET', '/', '', dict[], dict[], $query);
    }
}

final class TrimStringsFailingOnSkipCheck extends TrimStrings {
    <<__Override>>
    protected function shouldSkip(string $_key, vec<string> $_except): bool {
        throw new \Exception(
            'Non-string values should not check trimming exclusions.',
        );
    }
}

final class TrimStringsWithExceptAttribute extends TrimStrings {
    protected vec<string> $except = vec['foo', 'bar'];
}

<<__EntryPoint>>
async function laravel_foundation_http_middleware_trim_strings_test(
): Awaitable<void> {
    await (new TrimStringsTest())->run();
}
