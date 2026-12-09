namespace Hacklar\Test\Laravel\Auth;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\Middleware\EnsureEmailIsVerified;
use type Illuminate\Http\{Request, Response};

/**
 * Port of laravel/framework tests/Auth/EnsureEmailIsVerifiedTest.php.
 *
 * Hack differences: Laravel's static redirectTo('route.name') returns the
 * middleware string 'Illuminate\Auth\Middleware\EnsureEmailIsVerified:route.name'.
 * Middleware is a typed closure here and the notice is a path, so
 * redirectTo() is an instance method returning the closure, and the case
 * checks that an unverified browser request is sent to that notice.
 */
final class EnsureEmailIsVerifiedTest extends TestCase {
    public async function testItCanGenerateDefinitionViaStaticMethod(
    ): Awaitable<void> {
        $middleware = new EnsureEmailIsVerified(
            async $_principal ==> false,
            '/email/verify',
        );
        $request = Request::create(
            '/dashboard',
            'GET',
            dict[],
            dict[],
            dict[],
            dict['HTTP_ACCEPT' => 'text/html'],
        );
        $request->setRequestUser('1', null);

        $response = await $middleware->redirectTo('/route/name')(
            $request,
            async $_ ==> new Response('next'),
        );

        self::assertSame(303, $response->getStatusCode());
        self::assertSame('/route/name', $response->headers['Location'] ?? '');
    }
}

<<__EntryPoint>>
async function laravel_auth_ensure_email_is_verified_test(): Awaitable<void> {
    await (new EnsureEmailIsVerifiedTest())->run();
}
