namespace Hacklar\Test\Laravel\Http\Middleware;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\Middleware\SetCacheHeaders as Cache;
use type Illuminate\Http\{Request, Response};

/**
 * Port of laravel/framework tests/Http/Middleware/CacheTest.php.
 *
 * Laravel's using() returns the middleware string; here using() returns
 * the middleware closure, so the definition test checks signature(), the
 * option string using() passes on. Symfony's BinaryFileResponse and
 * StreamedResponse are Response::file() and Response::stream(). The
 * middleware is awaited, and response headers are read from its header
 * dict. HHVM has no xxh128, so the generated ETag is the content's MD5
 * hash rather than Laravel's xxh128 value.
 */
final class CacheTest extends TestCase {
    public function testItCanGenerateDefinitionViaStaticMethod(): void {
        self::assertSame(
            'max_age=120;no-transform;s_maxage=60;',
            Cache::signature('max_age=120;no-transform;s_maxage=60;'),
        );
        self::assertSame(
            'max_age=120;no-transform;s_maxage=60',
            Cache::signature('max_age=120;no-transform;s_maxage=60'),
        );
        self::assertSame(
            'max_age=120;no-transform;s_maxage=60;etag',
            Cache::signature(dict[
                0 => 'max_age=120',
                1 => 'no-transform',
                2 => 's_maxage=60',
                'etag' => true,
            ]),
        );
        self::assertSame(
            'max_age=120;no-transform;s_maxage=60',
            Cache::signature(dict[
                'max_age' => 120,
                0 => 'no-transform',
                's_maxage' => '60',
            ]),
        );
    }

    public async function testDoNotSetHeaderWhenMethodNotCacheable(
    ): Awaitable<void> {
        $request = new Request('PUT', '/');
        $response = await (new Cache())->handle(
            $request,
            async $_ ==> new Response('Hello Laravel'),
            'max_age=120;s_maxage=60',
        );
        self::assertNull($response->getMaxAge());
    }

    public async function testDoNotSetHeaderWhenNoContent(): Awaitable<void> {
        $response = await (new Cache())->handle(
            new Request('GET', '/'),
            async $_ ==> new Response(),
            'max_age=120;s_maxage=60',
        );
        self::assertNull($response->getMaxAge());
        self::assertNull($response->getEtag());
    }

    public async function testSetHeaderToFileResponseEvenWithNoContent(
    ): Awaitable<void> {
        $response = await (new Cache())->handle(
            new Request('GET', '/'),
            async $_ ==> Response::file(__FILE__, 'text/plain'),
            'max_age=120;s_maxage=60',
        );
        self::assertNotNull($response->getMaxAge());
    }

    public async function testSetHeaderToDownloadResponseEvenWithNoContent(
    ): Awaitable<void> {
        $response = await (new Cache())->handle(
            new Request('GET', '/'),
            async $_ ==> Response::stream('text/plain', () ==> vec['test']),
            'max_age=120;s_maxage=60',
        );
        self::assertNotNull($response->getMaxAge());
    }

    public async function testAddHeaders(): Awaitable<void> {
        $response = await (new Cache())->handle(
            new Request('GET', '/'),
            async $_ ==> new Response('some content'),
            'max_age=100;s_maxage=200;etag=ABC',
        );
        self::assertSame('"ABC"', $response->getEtag());
        self::assertSame(
            'max-age=100, public, s-maxage=200',
            $response->headers['Cache-Control'] ?? null,
        );
    }

    public async function testAddCacheHeadersForMethodHEAD(): Awaitable<void> {
        $response = await (new Cache())->handle(
            new Request('HEAD', '/'),
            async $_ ==> new Response(),
            'max_age=120;s_maxage=60',
        );
        self::assertNotNull($response->getMaxAge());
    }

    public async function testAddHeadersUsingArray(): Awaitable<void> {
        $response = await (new Cache())->handle(
            new Request('GET', '/'),
            async $_ ==> new Response('some content'),
            dict['max_age' => 100, 's_maxage' => 200, 'etag' => 'ABC'],
        );
        self::assertSame('"ABC"', $response->getEtag());
        self::assertSame(
            'max-age=100, public, s-maxage=200',
            $response->headers['Cache-Control'] ?? null,
        );
    }

    public async function testGenerateEtag(): Awaitable<void> {
        $response = await (new Cache())->handle(
            new Request('GET', '/'),
            async $_ ==> new Response('some content'),
            'etag;max_age=100;s_maxage=200',
        );
        self::assertSame('"'.\md5('some content').'"', $response->getEtag());
        self::assertSame(
            'max-age=100, public, s-maxage=200',
            $response->headers['Cache-Control'] ?? null,
        );
    }

    public async function testDoesNotOverrideEtag(): Awaitable<void> {
        $response = await (new Cache())->handle(
            new Request('GET', '/'),
            async $_ ==> (new Response('some content'))->setEtag('XYZ'),
            'etag',
        );
        self::assertSame('"XYZ"', $response->getEtag());
    }

    public async function testIsNotModified(): Awaitable<void> {
        $request = new Request(
            'GET',
            '/',
            '',
            dict['if-none-match' => '"'.\md5('some content').'"'],
        );
        $response = await (new Cache())->handle(
            $request,
            async $_ ==> new Response('some content'),
            'etag;max_age=100;s_maxage=200',
        );
        self::assertSame(304, $response->getStatusCode());
    }

    public async function testInvalidOption(): Awaitable<void> {
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> (new Cache())->handle(
                new Request('GET', '/'),
                async $_ ==> new Response('some content'),
                'invalid',
            ),
        );
    }

    public async function testLastModifiedUnixTime(): Awaitable<void> {
        $time = \time();
        $response = await (new Cache())->handle(
            new Request('GET', '/'),
            async $_ ==> new Response('some content'),
            'last_modified='.(string)$time,
        );
        self::assertSame($time, $response->getLastModified()?->getTimestamp());
    }

    public async function testLastModifiedStringDate(): Awaitable<void> {
        $birthdate = '1973-04-09 10:10:10';
        $response = await (new Cache())->handle(
            new Request('GET', '/'),
            async $_ ==> new Response('some content'),
            'last_modified='.$birthdate,
        );
        self::assertSame(
            (new \DateTimeImmutable($birthdate))->getTimestamp(),
            $response->getLastModified()?->getTimestamp(),
        );
    }

    public async function testTrailingDelimiterIgnored(): Awaitable<void> {
        $time = \time();
        $response = await (new Cache())->handle(
            new Request('GET', '/'),
            async $_ ==> new Response('some content'),
            'last_modified='.(string)$time.';',
        );
        self::assertSame($time, $response->getLastModified()?->getTimestamp());
    }

    public async function testItDoesNotSetEtagHeadersForBinaryContent(
    ): Awaitable<void> {
        $response = await (new Cache())->handle(
            new Request('GET', '/'),
            async $_ ==> Response::file(__FILE__, 'text/plain'),
            'etag',
        );
        self::assertNull($response->getEtag());
    }
}

<<__EntryPoint>>
async function laravel_http_middleware_cache_test(): Awaitable<void> {
    await (new CacheTest())->run();
}
