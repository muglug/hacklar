namespace Hacklar\Test\Laravel\Foundation\Http\Middleware;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\Exceptions\MalformedUrlException;
use type Illuminate\Http\Middleware\ValidatePathEncoding;
use type Illuminate\Http\{Request, Response};

/**
 * Port of laravel/framework
 * tests/Foundation/Http/Middleware/ValidatePathEncodingTest.php.
 *
 * The TestWith cases are loops, the request is built with the path
 * directly rather than from a Symfony request's server bag, and the
 * middleware is awaited.
 */
final class ValidatePathEncodingTest extends TestCase {
    public async function testValidPathsArePassing(): Awaitable<void> {
        foreach (
            vec[
                '/',
                'valid-path',
                'ä',
                'with%20space',
                '%E6%B1%89%E5%AD%97%E5%AD%97%E7%AC%A6%E9%9B%86',
            ] as $path
        ) {
            $response = await (new ValidatePathEncoding())->handle(
                new Request('GET', $path),
                async $_ ==> new Response('OK'),
            );
            self::assertSame(200, $response->status());
            self::assertSame('OK', $response->content());
        }
    }

    public async function testInvalidPathsAreFailing(): Awaitable<void> {
        foreach (vec['%C0', '%c0'] as $path) {
            try {
                await (new ValidatePathEncoding())->handle(
                    new Request('GET', $path),
                    async $_ ==> new Response('OK'),
                );
                self::fail('MalformedUrlExceptions should have been thrown.');
            } catch (MalformedUrlException $e) {
                self::assertSame(400, $e->status);
                self::assertSame('Malformed URL.', $e->getMessage());
            }
        }
    }
}

<<__EntryPoint>>
async function laravel_foundation_http_middleware_validate_path_encoding_test(
): Awaitable<void> {
    await (new ValidatePathEncodingTest())->run();
}
