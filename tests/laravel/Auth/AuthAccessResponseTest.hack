namespace Hacklar\Test\Laravel\Auth;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\Access\{AuthorizationException, Response};

/**
 * Port of laravel/framework tests/Auth/AuthAccessResponseTest.php.
 *
 * Exception::getCode() is an int in Hack, so the string 'some_code' that
 * PHP's getCode() returns is read from $e->response()->code() instead;
 * integer codes are still checked with getCode(). assertEquals on the
 * same Response object is assertSame, and (string) $response is
 * $response->__toString(), as Hack casts only primitives to string.
 */
final class AuthAccessResponseTest extends TestCase {
    public function testAllowMethod(): void {
        $response = Response::allow('some message', 'some_code');

        self::assertTrue($response->allowed());
        self::assertFalse($response->denied());
        self::assertSame('some message', $response->message());
        self::assertSame('some_code', $response->code());
    }

    public function testDenyMethod(): void {
        $response = Response::deny('some message', 'some_code');

        self::assertTrue($response->denied());
        self::assertFalse($response->allowed());
        self::assertSame('some message', $response->message());
        self::assertSame('some_code', $response->code());
    }

    public function testDenyMethodWithNoMessageReturnsNull(): void {
        $response = Response::deny();

        self::assertNull($response->message());
    }

    public function testItSetsEmptyStatusOnExceptionWhenAuthorizing(): void {
        try {
            Response::deny('foo', 3)->authorize();
            self::fail('Expected an AuthorizationException.');
        } catch (AuthorizationException $e) {
            self::assertNull($e->status());
            self::assertFalse($e->hasStatus());
            self::assertSame('foo', $e->response()?->message());
            self::assertSame('foo', $e->getMessage());
            self::assertSame(3, $e->getCode());
        }
    }

    public function testItSetsStatusOnExceptionWhenAuthorizing(): void {
        $expect = (
            (function(): Response) $make,
            int $status,
            ?string $message,
            int $code,
        ) ==> {
            try {
                $make()->authorize();
                self::fail('Expected an AuthorizationException.');
            } catch (AuthorizationException $e) {
                self::assertSame($status, $e->status());
                self::assertTrue($e->hasStatus());
                self::assertSame($message, $e->response()?->message());
                self::assertSame(
                    $message ?? 'This action is unauthorized.',
                    $e->getMessage(),
                );
                self::assertSame($code, $e->getCode());
            }
        };

        $expect(
            () ==> Response::deny('foo', 3)->withStatus(418),
            418,
            'foo',
            3,
        );
        $expect(() ==> Response::deny('foo', 3)->asNotFound(), 404, 'foo', 3);
        $expect(() ==> Response::denyWithStatus(444), 444, null, 0);
        $expect(() ==> Response::denyWithStatus(444, 'foo', 3), 444, 'foo', 3);
        $expect(() ==> Response::denyAsNotFound(), 404, null, 0);
        $expect(() ==> Response::denyAsNotFound('foo', 3), 404, 'foo', 3);
    }

    public function testAuthorizeMethodThrowsAuthorizationExceptionWhenResponseDenied(
    ): void {
        $response = Response::deny('Some message.', 'some_code');

        try {
            $response->authorize();
        } catch (AuthorizationException $e) {
            self::assertSame('Some message.', $e->getMessage());
            self::assertSame('some_code', $e->response()?->code());
            self::assertSame($response, $e->response());
        }
    }

    public function testAuthorizeMethodThrowsAuthorizationExceptionWithDefaultMessage(
    ): void {
        $response = Response::deny();

        try {
            $response->authorize();
        } catch (AuthorizationException $e) {
            self::assertSame('This action is unauthorized.', $e->getMessage());
        }
    }

    public function testThrowIfNeededDoesntThrowAuthorizationExceptionWhenResponseAllowed(
    ): void {
        $response = Response::allow('Some message.', 'some_code');

        self::assertSame($response, $response->authorize());
    }

    public function testCastingToStringReturnsMessage(): void {
        $response = new Response(true, 'some data');
        self::assertSame('some data', $response->__toString());

        $response = new Response(false, null);
        self::assertSame('', $response->__toString());
    }

    public function testResponseToArrayMethod(): void {
        $response = new Response(false, 'Not allowed.', 'some_code');

        self::assertEquals(
            dict[
                'allowed' => false,
                'message' => 'Not allowed.',
                'code' => 'some_code',
            ],
            $response->toArray(),
        );
    }
}

<<__EntryPoint>>
async function laravel_auth_access_response_test(): Awaitable<void> {
    await (new AuthAccessResponseTest())->run();
}
