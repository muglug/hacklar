namespace Hacklar\Test\Laravel\Http\Middleware;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\Middleware\PrefersJsonResponses;
use type Illuminate\Http\{Request, Response};

/**
 * Port of laravel/framework tests/Http/Middleware/PrefersJsonResponsesTest.php.
 *
 * Request headers are the request's lowercase header dict rather than a
 * HeaderBag, read with header(); "removing" Accept unsets it from the
 * dict. The middleware is awaited.
 */
final class PrefersJsonResponsesTest extends TestCase {
    public async function testItRewritesMissingAcceptHeader(): Awaitable<void> {
        $request = Request::create('/', 'GET');
        unset($request->headers['accept']);

        await self::runMiddleware($request);

        self::assertSame('application/json', $request->header('Accept'));
        self::assertFalse($request->hasHeader('X-Original-Accept'));
        self::assertTrue($request->wantsJson());
        self::assertTrue($request->expectsJson());
    }

    public async function testItRewritesEmptyAcceptHeader(): Awaitable<void> {
        $request = self::withAccept('');
        await self::runMiddleware($request);
        self::assertSame('application/json', $request->header('Accept'));
    }

    public async function testItRewritesStarSlashStarAcceptHeader(
    ): Awaitable<void> {
        $request = self::withAccept('*/*');
        await self::runMiddleware($request);
        self::assertSame('application/json', $request->header('Accept'));
        self::assertSame('*/*', $request->header('X-Original-Accept'));
        self::assertTrue($request->wantsJson());
    }

    public async function testItDoesNotRewriteBareStarAcceptHeader(
    ): Awaitable<void> {
        $request = self::withAccept('*');
        await self::runMiddleware($request);
        self::assertSame('*', $request->header('Accept'));
        self::assertFalse($request->hasHeader('X-Original-Accept'));
    }

    public async function testItRewritesApplicationWildcardAcceptHeader(
    ): Awaitable<void> {
        $request = self::withAccept('application/*');
        await self::runMiddleware($request);
        self::assertSame('application/json', $request->header('Accept'));
    }

    public async function testItRewritesBroadAcceptHeaderWithQualityParameter(
    ): Awaitable<void> {
        $request = self::withAccept('*/*;q=0.8');
        await self::runMiddleware($request);
        self::assertSame('application/json', $request->header('Accept'));
    }

    public async function testItRewritesMultipleBroadMarkers(
    ): Awaitable<void> {
        $request = self::withAccept('application/*, */*;q=0.5');
        await self::runMiddleware($request);
        self::assertSame('application/json', $request->header('Accept'));
        self::assertSame(
            'application/*, */*;q=0.5',
            $request->header('X-Original-Accept'),
        );
    }

    public async function testItInvokesNextAndReturnsItsResponse(
    ): Awaitable<void> {
        $request = self::withAccept('*/*');
        $called = new \HH\Lib\Ref(false);
        $expected = new Response('ok');

        $result = await (new PrefersJsonResponses())->handle(
            $request,
            async $passed ==> {
                $called->value = true;
                self::assertSame($request, $passed);
                return $expected;
            },
        );

        self::assertTrue($called->value);
        self::assertSame($expected, $result);
    }

    public async function testItLeavesExplicitHtmlAcceptHeader(
    ): Awaitable<void> {
        $request = self::withAccept('text/html');
        await self::runMiddleware($request);
        self::assertSame('text/html', $request->header('Accept'));
        self::assertFalse($request->wantsJson());
    }

    public async function testItLeavesExplicitXmlAcceptHeader(
    ): Awaitable<void> {
        $request = self::withAccept('application/xml');
        await self::runMiddleware($request);
        self::assertSame('application/xml', $request->header('Accept'));
    }

    public async function testItLeavesExplicitPlainTextAcceptHeader(
    ): Awaitable<void> {
        $request = self::withAccept('text/plain');
        await self::runMiddleware($request);
        self::assertSame('text/plain', $request->header('Accept'));
    }

    public async function testItLeavesMultiValueExplicitAcceptList(
    ): Awaitable<void> {
        $request = self::withAccept('text/html, text/plain');
        await self::runMiddleware($request);
        self::assertSame('text/html, text/plain', $request->header('Accept'));
        self::assertFalse($request->wantsJson());
    }

    public async function testItLeavesMixedBroadAndExplicitAcceptList(
    ): Awaitable<void> {
        $request = self::withAccept(
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        );
        await self::runMiddleware($request);
        self::assertSame(
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            $request->header('Accept'),
        );
        self::assertFalse($request->hasHeader('X-Original-Accept'));
    }

    public async function testItLeavesWildcardFirstMixedAcceptList(
    ): Awaitable<void> {
        $request = self::withAccept('*/*, text/html');
        await self::runMiddleware($request);
        self::assertSame('*/*, text/html', $request->header('Accept'));
    }

    public async function testItLeavesExplicitJsonAcceptHeader(
    ): Awaitable<void> {
        $request = self::withAccept('application/json');
        await self::runMiddleware($request);
        self::assertSame('application/json', $request->header('Accept'));
        self::assertTrue($request->wantsJson());
    }

    public async function testItDoesNotMutateBodyMethodUriQueryOrOtherHeaders(
    ): Awaitable<void> {
        $request = Request::create(
            '/resource?page=2',
            'POST',
            dict['foo' => 'bar'],
            dict[],
            dict[],
            dict[
                'HTTP_ACCEPT' => '*/*',
                'HTTP_X_CUSTOM' => 'value',
                'CONTENT_TYPE' => 'application/x-www-form-urlencoded',
            ],
            'raw-body',
        );
        $originalMethod = $request->method;
        $originalPath = $request->path();
        $originalQuery = $request->query;
        $originalBody = $request->body;
        $originalCustomHeader = $request->header('X-Custom');

        await self::runMiddleware($request);

        self::assertSame($originalMethod, $request->method);
        self::assertSame($originalPath, $request->path());
        self::assertSame($originalQuery, $request->query);
        self::assertSame($originalBody, $request->body);
        self::assertSame($originalCustomHeader, $request->header('X-Custom'));
        self::assertSame('application/json', $request->header('Accept'));
        self::assertSame('*/*', $request->header('X-Original-Accept'));
    }

    private static function withAccept(string $accept): Request {
        return Request::create(
            '/',
            'GET',
            dict[],
            dict[],
            dict[],
            dict['HTTP_ACCEPT' => $accept],
        );
    }

    private static async function runMiddleware(
        Request $request,
    ): Awaitable<void> {
        await (new PrefersJsonResponses())
            ->handle($request, async $_ ==> new Response('ok'));
    }
}

<<__EntryPoint>>
async function laravel_http_middleware_prefers_json_responses_test(
): Awaitable<void> {
    await (new PrefersJsonResponsesTest())->run();
}
