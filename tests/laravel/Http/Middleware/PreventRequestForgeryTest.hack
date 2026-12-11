namespace Hacklar\Test\Laravel\Http\Middleware;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\Http\Middleware\PreventRequestForgery;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Http\Exceptions\OriginMismatchException;
use type Illuminate\Session\{
    ArraySessionHandler,
    Store,
    TokenMismatchException,
};

/**
 * Port of laravel/framework tests/Http/Middleware/PreventRequestForgeryTest.php.
 *
 * The middleware needs no application or encrypter; the stub's
 * runningUnitTests() override is not needed, as the Hack middleware has no
 * unit-test bypass, and the XSRF-TOKEN cookie it adds is not asserted.
 * test_xsrf_cookie_and_serialization_flags is a Hack addition for
 * shouldAddXsrfTokenCookie() and serialized().
 */
final class PreventRequestForgeryTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        PreventRequestForgery::flushState();
    }

    public function test_xsrf_cookie_and_serialization_flags(): void {
        $middleware = new PreventRequestForgery();
        self::assertTrue($middleware->shouldAddXsrfTokenCookie());
        self::assertFalse(PreventRequestForgery::serialized());

        PreventRequestForgery::useOriginOnly();
        self::assertFalse($middleware->shouldAddXsrfTokenCookie());
    }

    public async function test_same_origin_header_passes(): Awaitable<void> {
        $request =
            self::createRequest(dict['HTTP_SEC_FETCH_SITE' => 'same-origin']);

        $response = await self::handle($request);

        self::assertSame('OK', $response->getContent());
    }

    public async function test_same_site_header_rejected_by_default(
    ): Awaitable<void> {
        $request =
            self::createRequest(dict['HTTP_SEC_FETCH_SITE' => 'same-site']);

        await self::assertThrowsAsync(
            TokenMismatchException::class,
            () ==> self::handle($request),
        );
    }

    public async function test_same_site_header_passes_when_allowed(
    ): Awaitable<void> {
        PreventRequestForgery::allowSameSite();

        $request =
            self::createRequest(dict['HTTP_SEC_FETCH_SITE' => 'same-site']);

        $response = await self::handle($request);

        self::assertSame('OK', $response->getContent());
    }

    public async function test_cross_site_with_valid_token_passes(
    ): Awaitable<void> {
        $request = self::createRequest(
            dict['HTTP_SEC_FETCH_SITE' => 'cross-site'],
            'test-token',
        );

        $response = await self::handle($request);

        self::assertSame('OK', $response->getContent());
    }

    public async function test_cross_site_without_token_fails(
    ): Awaitable<void> {
        $request =
            self::createRequest(dict['HTTP_SEC_FETCH_SITE' => 'cross-site']);

        await self::assertThrowsAsync(
            TokenMismatchException::class,
            () ==> self::handle($request),
        );
    }

    public async function test_missing_header_without_token_fails(
    ): Awaitable<void> {
        $request = self::createRequest();

        await self::assertThrowsAsync(
            TokenMismatchException::class,
            () ==> self::handle($request),
        );
    }

    public async function test_origin_only_mode_rejects_cross_site(
    ): Awaitable<void> {
        PreventRequestForgery::useOriginOnly();

        // Even with a valid token, origin-only mode rejects cross-site
        $request = self::createRequest(
            dict['HTTP_SEC_FETCH_SITE' => 'cross-site'],
            'test-token',
        );

        await self::assertThrowsAsync(
            OriginMismatchException::class,
            () ==> self::handle($request),
        );
    }

    public async function test_origin_only_mode_rejects_missing_header(
    ): Awaitable<void> {
        PreventRequestForgery::useOriginOnly();

        $request = self::createRequest(dict[], 'test-token');

        await self::assertThrowsAsync(
            OriginMismatchException::class,
            () ==> self::handle($request),
        );
    }

    public async function test_origin_only_mode_passes_same_origin(
    ): Awaitable<void> {
        PreventRequestForgery::useOriginOnly();

        $request =
            self::createRequest(dict['HTTP_SEC_FETCH_SITE' => 'same-origin']);

        $response = await self::handle($request);

        self::assertSame('OK', $response->getContent());
    }

    public async function test_query_request_without_token_fails(
    ): Awaitable<void> {
        $request = self::createRequest(
            dict['HTTP_SEC_FETCH_SITE' => 'cross-site'],
            null,
            'QUERY',
        );

        await self::assertThrowsAsync(
            TokenMismatchException::class,
            () ==> self::handle($request),
        );
    }

    public async function test_query_request_with_valid_token_passes(
    ): Awaitable<void> {
        $request = self::createRequest(
            dict['HTTP_SEC_FETCH_SITE' => 'cross-site'],
            'test-token',
            'QUERY',
        );

        $response = await self::handle($request);

        self::assertEquals('OK', $response->getContent());
    }

    private static function handle(Request $request): Awaitable<Response> {
        return (new PreventRequestForgery())
            ->handle($request, async $_ ==> new Response('OK'));
    }

    private static function createRequest(
        dict<string, mixed> $server = dict[],
        ?string $token = null,
        string $method = 'POST',
    ): Request {
        $request = Request::create(
            'http://example.com/test',
            $method,
            $token is nonnull ? dict['_token' => $token] : dict[],
            dict[],
            dict[],
            $server,
        );

        $session = new Store('test', new ArraySessionHandler(10));
        $session->put('_token', 'test-token');
        $request->setLaravelSession($session);

        return $request;
    }
}

<<__EntryPoint>>
async function laravel_http_middleware_prevent_request_forgery_test(
): Awaitable<void> {
    await (new PreventRequestForgeryTest())->run();
}
