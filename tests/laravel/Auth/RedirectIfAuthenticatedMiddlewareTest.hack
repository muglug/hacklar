namespace Hacklar\Test\Laravel\Auth;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\{AuthManager, GenericUser};
use type Illuminate\Auth\Middleware\RedirectIfAuthenticated;
use type Illuminate\Http\{RedirectResponse, Request, Response};

/**
 * Port of laravel/framework tests/Auth/RedirectIfAuthenticatedMiddlewareTest.php.
 *
 * Hack differences: Laravel's static using() returns the middleware string
 * 'Illuminate\Auth\Middleware\RedirectIfAuthenticated:foo,bar'. Middleware
 * is a typed closure here, so using() is an instance method returning the
 * closure bound to those guards; the case checks that each named guard is
 * consulted instead of comparing the string.
 */
final class RedirectIfAuthenticatedMiddlewareTest extends TestCase {
    public async function testItCanGenerateDefinitionViaStaticMethod(
    ): Awaitable<void> {
        $middleware = new RedirectIfAuthenticated<GenericUser>(self::auth());
        $next = async (Request $_) ==> new Response('next');

        foreach (
            vec[
                tuple(vec['foo'], vec['foo']),
                tuple(vec['foo', 'bar'], vec['bar']),
                tuple(vec['foo', 'bar', 'baz'], vec['baz']),
            ] as list($guards, $signedIn)
        ) {
            $response = await $middleware->using(
                $guards[0],
                ...\HH\Lib\Vec\drop($guards, 1)
            )(self::request($signedIn), $next);
            self::assertInstanceOf(RedirectResponse::class, $response);

            $response = await $middleware->using(
                $guards[0],
                ...\HH\Lib\Vec\drop($guards, 1)
            )(self::request(vec['other']), $next);
            self::assertSame('next', $response->getContent());
        }
    }

    // Each guard signs in the user when its name is in the request's
    // "signed" header.
    private static function auth(): AuthManager<GenericUser> {
        $auth = new AuthManager<GenericUser>(
            'foo',
            dict[
                'foo' => shape('driver' => 'foo'),
                'bar' => shape('driver' => 'bar'),
                'baz' => shape('driver' => 'baz'),
                'other' => shape('driver' => 'other'),
            ],
        );
        foreach (vec['foo', 'bar', 'baz', 'other'] as $name)
            $auth->viaRequest(
                $name,
                async ($request, $_provider) ==> \HH\Lib\C\contains(
                    \HH\Lib\Str\split($request->header('signed') ?? '', ','),
                    $name,
                )
                    ? new GenericUser(dict['id' => 1])
                    : null,
                $user ==> (string)$user->getAuthIdentifier(),
            );
        return $auth;
    }

    private static function request(vec<string> $signed): Request {
        return Request::create(
            '/',
            'GET',
            dict[],
            dict[],
            dict[],
            dict['HTTP_SIGNED' => \HH\Lib\Str\join($signed, ',')],
        );
    }
}

<<__EntryPoint>>
async function laravel_auth_redirect_if_authenticated_middleware_test(
): Awaitable<void> {
    await (new RedirectIfAuthenticatedMiddlewareTest())->run();
}
