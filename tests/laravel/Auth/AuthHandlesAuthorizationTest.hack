namespace Hacklar\Test\Laravel\Auth;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\Access\{AuthorizationException, Response};

final class AuthHandlesAuthorizationTestPolicy {
    use \Illuminate\Auth\Access\HandlesAuthorization;

    public function __construct(
        private (function(
            AuthHandlesAuthorizationTestPolicy,
        ): Response) $invoke,
    ) {}

    public function invoke(): Response {
        $invoke = $this->invoke;
        return $invoke($this);
    }

    public function callDeny(?string $message, mixed $code): Response {
        return $this->deny($message, $code);
    }
}

/**
 * Port of laravel/framework tests/Auth/AuthHandlesAuthorizationTest.php.
 *
 * The anonymous __invoke classes become one policy class using the trait,
 * whose invoke() runs the closure given to it; the test case itself uses
 * the trait as upstream does.
 */
final class AuthHandlesAuthorizationTest extends TestCase {
    use \Illuminate\Auth\Access\HandlesAuthorization;

    public function testAllowMethod(): void {
        $response = $this->allow('some message', 'some_code');

        self::assertTrue($response->allowed());
        self::assertFalse($response->denied());
        self::assertSame('some message', $response->message());
        self::assertSame('some_code', $response->code());
    }

    public function testDenyMethod(): void {
        $response = $this->deny('some message', 'some_code');

        self::assertTrue($response->denied());
        self::assertFalse($response->allowed());
        self::assertSame('some message', $response->message());
        self::assertSame('some_code', $response->code());
    }

    public function testDenyHasNullStatus(): void {
        $class = new AuthHandlesAuthorizationTestPolicy(
            $policy ==> $policy->callDeny('xxxx', 321),
        );

        try {
            $class->invoke()->authorize();
            self::fail();
        } catch (AuthorizationException $e) {
            self::assertFalse($e->hasStatus());
            self::assertNull($e->status());
        }
    }

    public function testItCanDenyWithStatus(): void {
        $class = new AuthHandlesAuthorizationTestPolicy(
            $policy ==> $policy->denyWithStatus(418),
        );

        try {
            $class->invoke()->authorize();
            self::fail();
        } catch (AuthorizationException $e) {
            self::assertTrue($e->hasStatus());
            self::assertSame(418, $e->status());
            self::assertSame('This action is unauthorized.', $e->getMessage());
            self::assertSame(0, $e->getCode());
        }

        $class = new AuthHandlesAuthorizationTestPolicy(
            $policy ==> $policy->denyWithStatus(418, 'foo', 3),
        );

        try {
            $class->invoke()->authorize();
            self::fail();
        } catch (AuthorizationException $e) {
            self::assertTrue($e->hasStatus());
            self::assertSame(418, $e->status());
            self::assertSame('foo', $e->getMessage());
            self::assertSame(3, $e->getCode());
        }
    }

    public function testItCanDenyAsNotFound(): void {
        $class = new AuthHandlesAuthorizationTestPolicy(
            $policy ==> $policy->denyAsNotFound(),
        );

        try {
            $class->invoke()->authorize();
            self::fail();
        } catch (AuthorizationException $e) {
            self::assertTrue($e->hasStatus());
            self::assertSame(404, $e->status());
            self::assertSame('This action is unauthorized.', $e->getMessage());
            self::assertSame(0, $e->getCode());
        }

        $class = new AuthHandlesAuthorizationTestPolicy(
            $policy ==> $policy->denyAsNotFound('foo', 3),
        );

        try {
            $class->invoke()->authorize();
            self::fail();
        } catch (AuthorizationException $e) {
            self::assertTrue($e->hasStatus());
            self::assertSame(404, $e->status());
            self::assertSame('foo', $e->getMessage());
            self::assertSame(3, $e->getCode());
        }
    }
}

<<__EntryPoint>>
async function laravel_auth_handles_authorization_test(): Awaitable<void> {
    await (new AuthHandlesAuthorizationTest())->run();
}
