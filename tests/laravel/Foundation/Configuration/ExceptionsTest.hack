namespace Hacklar\Test\Laravel\Foundation\Configuration;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\Configuration\Exceptions;
use type Illuminate\Foundation\Exceptions\Handler;
use type Illuminate\Http\Request;

/**
 * Port of laravel/framework tests/Foundation/Configuration/ExceptionsTest.php.
 *
 * The handler is final and keeps its ignore lists private, so the
 * dont-report list is observed through shouldReport(), and
 * shouldReturnJson() through the rendered response's Content-Type. An
 * HttpException is a Hacklar\HttpError. The request asks for HTML, as
 * the Hack handler's default for a request without an Accept header is
 * JSON.
 *
 * testThrottleAndDontRetry is a Hack addition for throttle(), dontRetry()
 * and dontRetryWhen(), which forward to the handler.
 *
 * Left out: the ModelNotFoundException half of testStopIgnoring. It
 * checks the list's contents; a ModelNotFoundException stays unreported
 * after it is removed, through RecordsNotFoundException, as in Laravel.
 */
final class ExceptionsTest extends TestCase {
    public function testStopIgnoring(): void {
        $handler = new Handler();
        $exceptions = new Exceptions($handler);
        $http = new \Hacklar\HttpError(404, 'Not Found');

        self::assertFalse($handler->shouldReport($http));

        $exceptions = $exceptions->stopIgnoring(vec[\Hacklar\HttpError::class]);

        self::assertInstanceOf(Exceptions::class, $exceptions);
        self::assertTrue($handler->shouldReport($http));
    }

    public function testThrottleAndDontRetry(): void {
        $handler = new Handler();
        $exceptions = new Exceptions($handler);
        $runtime = new \RuntimeException('runtime');
        $logic = new \LogicException('logic');

        self::assertSame(
            $exceptions,
            $exceptions->throttle(
                $e ==> $e is \LogicException
                    ? \Illuminate\Support\Lottery::odds(0)
                    : null,
            ),
        );
        self::assertTrue($handler->shouldReport($runtime));
        self::assertFalse($handler->shouldReport($logic));

        self::assertFalse($handler->shouldStopRetries($runtime));
        $exceptions->dontRetry(vec[\RuntimeException::class]);
        self::assertTrue($handler->shouldStopRetries($runtime));
        self::assertFalse($handler->shouldStopRetries($logic));
        $exceptions->dontRetryWhen($e ==> $e->getMessage() === 'logic');
        self::assertTrue($handler->shouldStopRetries($logic));
    }

    public async function testShouldRenderJsonWhen(): Awaitable<void> {
        $exceptions = new Exceptions(new Handler());

        self::assertFalse(await self::rendersJson($exceptions));

        $exceptions->shouldRenderJsonWhen(($_, $_) ==> true);

        self::assertTrue(await self::rendersJson($exceptions));

        $exceptions->shouldRenderJsonWhen(($_, $_) ==> false);

        self::assertFalse(await self::rendersJson($exceptions));
    }

    private static async function rendersJson(
        Exceptions $exceptions,
    ): Awaitable<bool> {
        // A browser request: Laravel's bare request renders HTML, where the
        // Hack handler answers JSON unless the request prefers HTML.
        $request = new Request('GET', '/');
        $request->headers['accept'] = 'text/html';
        $response = await $exceptions->handler
            ->handleAsync($request, new \Exception());
        return \HH\Lib\Str\starts_with(
            $response->headers['Content-Type'] ?? '',
            'application/json',
        );
    }
}

<<__EntryPoint>>
async function laravel_foundation_configuration_exceptions_test(
): Awaitable<void> {
    await (new ExceptionsTest())->run();
}
