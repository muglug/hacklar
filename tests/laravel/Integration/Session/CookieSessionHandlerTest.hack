namespace Hacklar\Test\Laravel\Integration\Session;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Contracts\Encryption\Encrypter as EncrypterContract;
use type Illuminate\Encryption\Encrypter;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Session\SessionManager;
use type Illuminate\Session\Middleware\StartSession;

/**
 * Port of laravel/framework tests/Integration/Session/CookieSessionHandlerTest.php.
 *
 * The 'web' group is StartSession over a SessionManager on the cookie
 * driver, with the session settings given as its SessionConfig and the
 * app key as the bound encrypter. The cookies are read without
 * decryption. The payload cookie's name is the session ID behind a
 * hacklar_session_ prefix, where Laravel names it by the ID alone.
 *
 * Left out: testCookieSessionInheritsRequestSecureState. A cookie without
 * an explicit secure flag is always Secure here, where Symfony takes the
 * request's scheme.
 */
final class CookieSessionHandlerTest extends ApplicationTestCase {
    public async function testCookieSessionDriverCookiesCanExpireOnClose(
    ): Awaitable<void> {
        $this->app()->instance<EncrypterContract>(
            new Encrypter(\HH\Lib\Str\repeat('a', 16)),
        );
        $manager = new SessionManager(
            $this->app(),
            'cookie',
            null,
            shape('expire_on_close' => true, 'cookie' => 'laravel_session'),
        );
        $start = new StartSession($manager);
        $this->app()
            ->router()
            ->get('/', async $_ ==> new Response(''))
            ->middleware(vec[
                (Request $request, \HackCompat\Handler $next) ==>
                    $start->handle($request, $next),
            ]);

        $response = await $this->get('/');

        $sessionIdCookie = $response->getCookie('laravel_session', false)
            as nonnull;
        $id = $sessionIdCookie->getValue() as nonnull;
        $sessionValueCookie = \HH\Lib\C\findx(
            $response->cookies(),
            $cookie ==> \HH\Lib\Str\ends_with($cookie->getName(), '_'.$id),
        );
        self::assertEquals(0, $sessionIdCookie->getExpiresTime());
        self::assertEquals(0, $sessionValueCookie->getExpiresTime());
    }
}

<<__EntryPoint>>
async function laravel_integration_session_cookie_session_handler_test(
): Awaitable<void> {
    await (new CookieSessionHandlerTest())->run();
}
