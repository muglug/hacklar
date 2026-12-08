namespace Hacklar\Test\Laravel\Cookie\Middleware;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cookie\CookieJar;
use type Illuminate\Cookie\Middleware\AddQueuedCookiesToResponse;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Testing\TestResponse;

/**
 * Port of laravel/framework tests/Cookie/Middleware/AddQueuedCookiesToResponseTest.php.
 *
 * Responses keep cookies as Set-Cookie lines rather than in Symfony's
 * ResponseHeaderBag, so the cookies are read back through TestResponse's
 * cookies() and compared by their header strings, in queue order, in place
 * of the COOKIES_ARRAY domain/path/name map.
 */
final class AddQueuedCookiesToResponseTest extends TestCase {
    public async function testHandle(): Awaitable<void> {
        $cookieJar = new CookieJar();
        $cookieOne = $cookieJar->make('foo', 'bar', 0, '/path');
        $cookieTwo = $cookieJar->make('foo', 'rab', 0, '/');
        $cookieJar->queue($cookieOne);
        $cookieJar->queue($cookieTwo);
        $middleware = new AddQueuedCookiesToResponse($cookieJar);

        $response = await $middleware->handle(
            new Request('GET', '/'),
            async $_ ==> new Response(),
        );

        $cookies = (new TestResponse($response))->cookies();
        self::assertCount(2, $cookies);
        self::assertSame('/path', $cookies[0]->getPath());
        self::assertSame('bar', $cookies[0]->getValue());
        self::assertSame($cookieOne->__toString(), $cookies[0]->__toString());
        self::assertSame('/', $cookies[1]->getPath());
        self::assertSame('rab', $cookies[1]->getValue());
        self::assertSame($cookieTwo->__toString(), $cookies[1]->__toString());
    }
}

<<__EntryPoint>>
async function laravel_cookie_middleware_add_queued_cookies_to_response_test(
): Awaitable<void> {
    await (new AddQueuedCookiesToResponseTest())->run();
}
