namespace Hacklar\Test\Laravel\Integration\Cookie;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Foundation\Http\Middleware\VerifyCsrfToken;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Session\{NullSessionHandler, SessionManager};
use type Illuminate\Session\Middleware\StartSession;

/**
 * Port of laravel/framework tests/Integration/Cookie/CookieTest.php.
 *
 * The 'web' group is StartSession, over a SessionManager whose "fake-null"
 * driver is a NullSessionHandler, followed by VerifyCsrfToken; together
 * they send the XSRF-TOKEN and session cookies. Session settings are the
 * manager's SessionConfig rather than config keys, and Carbon's test time
 * is the application's Hacklar\Clock, frozen with freezeTime(). The
 * Exceptions::spy() render stub is not needed: the route does not throw.
 */
final class CookieTest extends ApplicationTestCase {
    private function webRoute(\Hacklar\SessionConfig $config): void {
        $manager = new SessionManager($this->app(), 'fake-null', null, $config);
        $manager->extend('fake-null', $_ ==> new NullSessionHandler());
        $start = new StartSession($manager);
        $csrf = new VerifyCsrfToken();
        $this->app()
            ->router()
            ->get('/', async $_ ==> new Response('hello world'))
            ->middleware(vec[
                (Request $request, \HackCompat\Handler $next) ==>
                    $start->handle($request, $next),
                (Request $request, \HackCompat\Handler $next) ==>
                    $csrf->handle($request, $next),
            ]);
    }

    public async function test_cookie_is_sent_back_with_proper_expire_time_when_should_expire_on_close(
    ): Awaitable<void> {
        $this->webRoute(shape('expire_on_close' => true));

        $response = await $this->get('/');

        self::assertCount(2, $response->cookies());
        self::assertEquals(0, $response->cookies()[1]->getExpiresTime());
    }

    public async function test_cookie_is_sent_back_with_proper_expire_time_with_respect_to_lifetime(
    ): Awaitable<void> {
        $this->webRoute(shape('expire_on_close' => false, 'lifetime' => 1));

        $now = $this->freezeTime() as \DateTimeInterface;

        $response = await $this->get('/');

        self::assertCount(2, $response->cookies());
        self::assertEquals(
            $now->getTimestamp() + 60,
            $response->cookies()[1]->getExpiresTime(),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_cookie_cookie_test(): Awaitable<void> {
    await (new CookieTest())->run();
}
