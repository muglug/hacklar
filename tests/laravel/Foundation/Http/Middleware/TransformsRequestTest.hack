namespace Hacklar\Test\Laravel\Foundation\Http\Middleware;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Foundation\Http\Middleware\{
    ConvertEmptyStringsToNull,
    TransformsRequest,
    TrimStrings,
};
use type Illuminate\Http\{Request, Response};
use type Illuminate\Http\Exceptions\PostTooLargeException;
use namespace HH\Lib\{Str, Vec};

/**
 * Port of laravel/framework tests/Foundation/Http/Middleware/TransformsRequestTest.php.
 *
 * Requests are built with their query, form and body rather than through
 * Symfony's Request; the providers yield middleware instances rather than
 * class names, and the anonymous subclasses are named ones, as Hack has
 * no anonymous classes. The $next closures return an empty response, as
 * handlers must, and expectException is a check around the awaited call.
 */
final class TransformsRequestTest extends TestCase {
    <<DataProvider('middlewareProvider')>>
    public async function testUnchangedNestedArraysAreNotCopied(
        TransformsRequest $middleware,
    ): Awaitable<void> {
        $request =
            self::jsonRequest('POST', '['.Str\repeat('[0],', 19999).'[0]]');
        $original = $request->json();
        $before = \memory_get_usage() as int;

        await $middleware->handle($request, async $_ ==> new Response('', 200));

        // Copying the 20,000 unchanged inner arrays would require several MiB.
        self::assertLessThan(
            1024 * 1024,
            (\memory_get_usage() as int) - $before,
        );
        self::assertSame($original, $request->json());
    }

    public function middlewareProvider(): vec<vec<mixed>> {
        return vec[
            vec[new TransformsRequest()],
            vec[new TrimStrings()],
            vec[new ConvertEmptyStringsToNull()],
        ];
    }

    <<DataProvider('amplifiedInputProvider')>>
    public async function testRejectsAmplifiedJsonKeys(
        TransformsRequest $middleware,
        mixed $value,
    ): Awaitable<void> {
        $key = Str\repeat('è', 197499);
        $request = self::jsonRequest(
            'POST',
            \json_encode(
                dict[$key => Vec\fill(100, $value)],
                \JSON_UNESCAPED_UNICODE,
            ) as string,
        );

        try {
            await $middleware->handle($request, $_ ==> {
                self::fail(
                    'An amplified request should not reach the next middleware.',
                );
            });

            self::fail('An amplified request should be rejected.');
        } catch (PostTooLargeException $e) {
            self::assertSame(413, $e->getStatusCode());
        }
    }

    public function amplifiedInputProvider(): vec<vec<mixed>> {
        $rows = vec[];
        foreach (
            vec[
                () ==> new TransformsRequest(),
                () ==> new TrimStrings(),
                () ==> new ConvertEmptyStringsToNull(),
            ] as $make
        ) {
            foreach (vec[0, ' value ', '', vec[]] as $value) {
                $rows[] = vec[$make(), $value];
            }
        }
        return $rows;
    }

    public async function testKeyBudgetIncludesNestedPathsAndPreservesDottedKeys(
    ): Awaitable<void> {
        $middleware = new TransformsRequestKeyAsValue();

        // The processed keys are "foo" (3 bytes) and "foo.bar" (7 bytes).
        await $middleware->handle(
            self::queryRequest(dict['foo' => dict['bar' => 'value']]),
            async $request ==> {
                self::assertSame('foo.bar', $request->input('foo.bar'));
                return new Response('', 200);
            },
        );

        await self::assertTooLarge(
            $middleware,
            self::queryRequest(dict['foo' => dict['bars' => 'value']]),
        );
    }

    public async function testKeyBudgetIsSharedAcrossParameterBags(
    ): Awaitable<void> {
        $middleware = new TransformsRequestWithSmallKeyBudget();

        $request = self::jsonRequest('POST', '{"foobar": 0}');
        $request->query['hello'] = 0;

        await self::assertTooLarge($middleware, $request);
    }

    public async function testKeyBudgetIsSharedAcrossQueryAndFormParameters(
    ): Awaitable<void> {
        $middleware = new TransformsRequestWithSmallKeyBudget();

        $request = new Request(
            'POST',
            '/',
            '',
            dict[],
            dict[],
            dict['hello' => '0'],
            '',
            dict['foobar' => 0],
        );

        await self::assertTooLarge($middleware, $request);
    }

    public async function testKeyBudgetResetsWhenMiddlewareIsReused(
    ): Awaitable<void> {
        $middleware = new TransformsRequestWithSmallKeyBudget();

        for ($i = 0; $i < 2; $i++) {
            await $middleware->handle(
                self::queryRequest(dict['1234567890' => 'value']),
                async $request ==> {
                    self::assertSame('value', $request->input('1234567890'));
                    return new Response('', 200);
                },
            );
        }

        try {
            await $middleware->handle(
                self::queryRequest(dict['12345678901' => 'value']),
                async $_ ==> new Response('', 200),
            );

            self::fail('The key budget should be exceeded.');
        } catch (PostTooLargeException $e) {
            self::assertSame(413, $e->getStatusCode());
        }

        await $middleware->handle(
            self::queryRequest(dict['1234567890' => 'value']),
            async $request ==> {
                self::assertSame('value', $request->input('1234567890'));
                return new Response('', 200);
            },
        );
    }

    public async function testTransformOncePerKeyWhenMethodIsGet(
    ): Awaitable<void> {
        $middleware = new TruncateInput();
        $request = self::queryRequest(dict['bar' => '123', 'baz' => 'abc']);

        await $middleware->handle($request, async $request ==> {
            self::assertSame('12', $request->get('bar'));
            self::assertSame('ab', $request->get('baz'));
            return new Response('', 200);
        });
    }

    public async function testTransformOncePerKeyWhenMethodIsPost(
    ): Awaitable<void> {
        $middleware = new ManipulateInput();
        $request = new Request(
            'POST',
            '/',
            '',
            dict[],
            dict[],
            dict['name' => 'Damian', 'beers' => 4],
            '',
            dict['age' => 28],
        );

        await $middleware->handle($request, async $request ==> {
            self::assertSame('Damian', $request->get('name'));
            self::assertEquals(27, $request->get('age'));
            self::assertEquals(5, $request->get('beers'));
            return new Response('', 200);
        });
    }

    public async function testTransformOncePerArrayKeysWhenMethodIsPost(
    ): Awaitable<void> {
        $middleware = new ManipulateArrayInput();
        $request = new Request(
            'POST',
            '/',
            '',
            dict[],
            dict[],
            dict['name' => 'Damian', 'beers' => vec[4, 8, 12]],
            '',
            dict['age' => vec[28, 56, 84]],
        );

        await $middleware->handle($request, async $request ==> {
            self::assertSame('Damian', $request->get('name'));
            self::assertEquals(vec[27, 55, 83], $request->get('age'));
            self::assertEquals(vec[5, 9, 13], $request->get('beers'));
            return new Response('', 200);
        });
    }

    public async function testTransformOncePerKeyWhenContentTypeIsJson(
    ): Awaitable<void> {
        $middleware = new ManipulateInput();
        $request = new Request(
            'GET',
            '/',
            \json_encode(dict['age' => 28]) as string,
            dict['content-type' => '/json'],
            dict[],
            dict['name' => 'Damian', 'beers' => 4],
        );

        await $middleware->handle($request, async $request ==> {
            self::assertSame('Damian', $request->input('name'));
            self::assertEquals(27, $request->input('age'));
            self::assertEquals(5, $request->input('beers'));
            return new Response('', 200);
        });
    }

    // expectException(PostTooLargeException::class) before the call.
    private static async function assertTooLarge(
        TransformsRequest $middleware,
        Request $request,
    ): Awaitable<void> {
        try {
            await $middleware->handle(
                $request,
                async $_ ==> new Response('', 200),
            );
        } catch (PostTooLargeException $_) {
            return;
        }
        self::fail(
            'Failed asserting that exception of type '.
            nameof PostTooLargeException.
            ' is thrown.',
        );
    }

    private static function jsonRequest(string $method, string $body): Request {
        return new Request(
            $method,
            '/',
            $body,
            dict['content-type' => 'application/json'],
        );
    }

    private static function queryRequest(
        dict<arraykey, mixed> $query,
    ): Request {
        return new Request('GET', '/', '', dict[], dict[], $query);
    }
}

final class TransformsRequestKeyAsValue extends TransformsRequest {
    protected int $maxKeyBytes = 10;

    <<__Override>>
    protected function transform(string $key, mixed $_value): mixed {
        return $key;
    }
}

final class TransformsRequestWithSmallKeyBudget extends TransformsRequest {
    protected int $maxKeyBytes = 10;
}

final class ManipulateInput extends TransformsRequest {
    <<__Override>>
    protected function transform(string $key, mixed $value): mixed {
        if ($key === 'beers') {
            $value = ($value as int) + 1;
        }

        if ($key === 'age') {
            $value = ($value as int) - 1;
        }

        return $value;
    }
}

final class ManipulateArrayInput extends TransformsRequest {
    <<__Override>>
    protected function transform(string $key, mixed $value): mixed {
        if (Str\contains($key, 'beers')) {
            $value = ($value as int) + 1;
        }

        if (Str\contains($key, 'age')) {
            $value = ($value as int) - 1;
        }

        return $value;
    }
}

final class TruncateInput extends TransformsRequest {
    <<__Override>>
    protected function transform(string $_key, mixed $value): mixed {
        $value = $value as string;
        return Str\slice($value, 0, Str\length($value) - 1);
    }
}

<<__EntryPoint>>
async function laravel_foundation_http_middleware_transforms_request_test(
): Awaitable<void> {
    await (new TransformsRequestTest())->run();
}
