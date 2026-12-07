namespace Hacklar\Test\Laravel\Integration\Http\Middleware;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\Middleware\{CorsOptions, HandleCors};
use type Illuminate\Http\{Request, Response};

/**
 * Port of laravel/framework tests/Integration/Http/Middleware/HandleCorsTest.php.
 *
 * The Orchestra application and its routes are replaced by calling the
 * middleware directly. Its next handler answers as the test's routes do:
 * POST web/ping and POST or PUT api/ping return "PONG", api/error aborts
 * with 500, api/validation fails validation and redirects back with 302,
 * and other requests are 404. The cors config is the middleware's
 * options; config()->set overrides are merged into them.
 */
final class HandleCorsTest extends TestCase {
    public async function testShouldReturnHeaderAssessControlAllowOriginWhenDontHaveHttpOriginOnRequest(
    ): Awaitable<void> {
        $crawler = await self::call(
            shape(),
            'OPTIONS',
            'api/ping',
            dict['access-control-request-method' => 'POST'],
        );
        self::assertSame(
            'http://localhost',
            self::header($crawler, 'Access-Control-Allow-Origin'),
        );
        self::assertEquals(204, $crawler->status);
    }

    public async function testOptionsAllowOriginAllowed(): Awaitable<void> {
        $crawler = await self::call(
            shape(),
            'OPTIONS',
            'api/ping',
            dict[
                'origin' => 'http://localhost',
                'access-control-request-method' => 'POST',
            ],
        );
        self::assertSame(
            'http://localhost',
            self::header($crawler, 'Access-Control-Allow-Origin'),
        );
        self::assertEquals(204, $crawler->status);
    }

    public async function testAllowAllOrigins(): Awaitable<void> {
        $crawler = await self::call(
            shape('allowed_origins' => vec['*']),
            'OPTIONS',
            'api/ping',
            dict[
                'origin' => 'http://laravel.com',
                'access-control-request-method' => 'POST',
            ],
        );
        self::assertSame(
            '*',
            self::header($crawler, 'Access-Control-Allow-Origin'),
        );
        self::assertEquals(204, $crawler->status);
    }

    public async function testAllowAllOriginsWildcard(): Awaitable<void> {
        $crawler = await self::call(
            shape('allowed_origins' => vec['*.laravel.com']),
            'OPTIONS',
            'api/ping',
            dict[
                'origin' => 'http://test.laravel.com',
                'access-control-request-method' => 'POST',
            ],
        );
        self::assertSame(
            'http://test.laravel.com',
            self::header($crawler, 'Access-Control-Allow-Origin'),
        );
        self::assertEquals(204, $crawler->status);
    }

    public async function testOriginsWildcardIncludesNestedSubdomains(
    ): Awaitable<void> {
        $crawler = await self::call(
            shape('allowed_origins' => vec['*.laravel.com']),
            'OPTIONS',
            'api/ping',
            dict[
                'origin' => 'http://api.service.test.laravel.com',
                'access-control-request-method' => 'POST',
            ],
        );
        self::assertSame(
            'http://api.service.test.laravel.com',
            self::header($crawler, 'Access-Control-Allow-Origin'),
        );
        self::assertEquals(204, $crawler->status);
    }

    public async function testAllowAllOriginsWildcardNoMatch(
    ): Awaitable<void> {
        $crawler = await self::call(
            shape('allowed_origins' => vec['*.laravel.com']),
            'OPTIONS',
            'api/ping',
            dict[
                'origin' => 'http://test.symfony.com',
                'access-control-request-method' => 'POST',
            ],
        );
        self::assertNull(self::header($crawler, 'Access-Control-Allow-Origin'));
    }

    public async function testOptionsAllowOriginAllowedNonExistingRoute(
    ): Awaitable<void> {
        $crawler = await self::call(
            shape(),
            'OPTIONS',
            'api/pang',
            dict[
                'origin' => 'http://localhost',
                'access-control-request-method' => 'POST',
            ],
        );
        self::assertSame(
            'http://localhost',
            self::header($crawler, 'Access-Control-Allow-Origin'),
        );
        self::assertEquals(204, $crawler->status);
    }

    public async function testOptionsAllowOriginNotAllowed(): Awaitable<void> {
        $crawler = await self::call(
            shape(),
            'OPTIONS',
            'api/ping',
            dict[
                'origin' => 'http://otherhost',
                'access-control-request-method' => 'POST',
            ],
        );
        self::assertSame(
            'http://localhost',
            self::header($crawler, 'Access-Control-Allow-Origin'),
        );
    }

    public async function testAllowMethodAllowed(): Awaitable<void> {
        $crawler = await self::call(
            shape(),
            'POST',
            'web/ping',
            dict[
                'origin' => 'http://localhost',
                'access-control-request-method' => 'POST',
            ],
        );
        self::assertNull(
            self::header($crawler, 'Access-Control-Allow-Methods'),
        );
        self::assertEquals(200, $crawler->status);
        self::assertSame('PONG', $crawler->getContent());
    }

    public async function testAllowMethodNotAllowed(): Awaitable<void> {
        $crawler = await self::call(
            shape(),
            'POST',
            'web/ping',
            dict[
                'origin' => 'http://localhost',
                'access-control-request-method' => 'PUT',
            ],
        );
        self::assertNull(
            self::header($crawler, 'Access-Control-Allow-Methods'),
        );
        self::assertEquals(200, $crawler->status);
    }

    public async function testAllowHeaderAllowedOptions(): Awaitable<void> {
        $crawler = await self::call(
            shape(),
            'OPTIONS',
            'api/ping',
            dict[
                'origin' => 'http://localhost',
                'access-control-request-method' => 'POST',
                'access-control-request-headers' => 'x-custom-1, x-custom-2',
            ],
        );
        self::assertSame(
            'x-custom-1, x-custom-2',
            self::header($crawler, 'Access-Control-Allow-Headers'),
        );
        self::assertEquals(204, $crawler->status);
        self::assertSame('', $crawler->getContent());
    }

    public async function testAllowHeaderAllowedWildcardOptions(
    ): Awaitable<void> {
        $crawler = await self::call(
            shape('allowed_headers' => vec['*']),
            'OPTIONS',
            'api/ping',
            dict[
                'origin' => 'http://localhost',
                'access-control-request-method' => 'POST',
                'access-control-request-headers' => 'x-custom-3',
            ],
        );
        self::assertSame(
            'x-custom-3',
            self::header($crawler, 'Access-Control-Allow-Headers'),
        );
        self::assertEquals(204, $crawler->status);
        self::assertSame('', $crawler->getContent());
    }

    public async function testAllowHeaderNotAllowedOptions(): Awaitable<void> {
        $crawler = await self::call(
            shape(),
            'OPTIONS',
            'api/ping',
            dict[
                'origin' => 'http://localhost',
                'access-control-request-method' => 'POST',
                'access-control-request-headers' => 'x-custom-3',
            ],
        );
        self::assertSame(
            'x-custom-1, x-custom-2',
            self::header($crawler, 'Access-Control-Allow-Headers'),
        );
    }

    public async function testAllowHeaderAllowed(): Awaitable<void> {
        $crawler = await self::call(
            shape(),
            'POST',
            'web/ping',
            dict[
                'origin' => 'http://localhost',
                'access-control-request-headers' => 'x-custom-1, x-custom-2',
            ],
        );
        self::assertNull(
            self::header($crawler, 'Access-Control-Allow-Headers'),
        );
        self::assertEquals(200, $crawler->status);
        self::assertSame('PONG', $crawler->getContent());
    }

    public async function testAllowHeaderAllowedWildcard(): Awaitable<void> {
        $crawler = await self::call(
            shape('allowed_headers' => vec['*']),
            'POST',
            'web/ping',
            dict[
                'origin' => 'http://localhost',
                'access-control-request-headers' => 'x-custom-3',
            ],
        );
        self::assertNull(
            self::header($crawler, 'Access-Control-Allow-Headers'),
        );
        self::assertEquals(200, $crawler->status);
        self::assertSame('PONG', $crawler->getContent());
    }

    public async function testAllowHeaderNotAllowed(): Awaitable<void> {
        $crawler = await self::call(
            shape(),
            'POST',
            'web/ping',
            dict[
                'origin' => 'http://localhost',
                'access-control-request-headers' => 'x-custom-3',
            ],
        );
        self::assertNull(
            self::header($crawler, 'Access-Control-Allow-Headers'),
        );
        self::assertEquals(200, $crawler->status);
    }

    public async function testError(): Awaitable<void> {
        $crawler = await self::call(
            shape(),
            'POST',
            'api/error',
            dict[
                'origin' => 'http://localhost',
                'access-control-request-method' => 'POST',
            ],
        );
        self::assertSame(
            'http://localhost',
            self::header($crawler, 'Access-Control-Allow-Origin'),
        );
        self::assertEquals(500, $crawler->status);
    }

    public async function testValidationException(): Awaitable<void> {
        $crawler = await self::call(
            shape(),
            'POST',
            'api/validation',
            dict[
                'origin' => 'http://localhost',
                'access-control-request-method' => 'POST',
            ],
        );
        self::assertSame(
            'http://localhost',
            self::header($crawler, 'Access-Control-Allow-Origin'),
        );
        self::assertEquals(302, $crawler->status);
    }

    private static async function call(
        CorsOptions $overrides,
        string $method,
        string $uri,
        dict<string, string> $headers,
    ): Awaitable<Response> {
        $options = shape(
            'paths' => vec['api/*'],
            'supports_credentials' => false,
            'allowed_origins' => vec['http://localhost'],
            'allowed_headers' => vec['X-Custom-1', 'X-Custom-2'],
            'allowed_methods' => vec['GET', 'POST'],
            'exposed_headers' => vec[],
            'max_age' => 0,
        );
        // The config()->set overrides the tests use.
        $options['allowed_origins'] =
            $overrides['allowed_origins'] ?? $options['allowed_origins'];
        $options['allowed_headers'] =
            $overrides['allowed_headers'] ?? $options['allowed_headers'];
        $middleware = new HandleCors($options);
        return await $middleware->handle(
            new Request($method, '/'.$uri, '', $headers),
            async $request ==> self::route($request),
        );
    }

    private static function route(Request $request): Response {
        $routes = dict[
            'POST /web/ping' => 200,
            'POST /api/ping' => 200,
            'PUT /api/ping' => 200,
            'POST /api/error' => 500,
            'POST /api/validation' => 302,
        ];
        $status = $routes[$request->method.' '.$request->path] ?? 404;
        return new Response($status === 200 ? 'PONG' : '', $status);
    }

    private static function header(Response $response, string $name): ?string {
        return $response->headers[$name] ?? null;
    }
}

<<__EntryPoint>>
async function laravel_integration_http_middleware_handle_cors_test(
): Awaitable<void> {
    await (new HandleCorsTest())->run();
}
