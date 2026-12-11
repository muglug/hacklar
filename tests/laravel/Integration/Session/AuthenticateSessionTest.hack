namespace Hacklar\Test\Laravel\Integration\Session;

use type Hacklar\{Executor, Sql};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\{AuthManager, AuthenticationException, GenericUser};
use type Illuminate\Hashing\BcryptHasher;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Session\{ArraySessionHandler, Store};
use type Illuminate\Session\Middleware\AuthenticateSession;

/**
 * Port of laravel/framework tests/Integration/Session/AuthenticateSessionTest.php.
 *
 * The middleware runs over AuthManager::database() on an in-memory SQLite
 * database (a users table and Hacklar\BrowserAuth's lara_sessions), and
 * each request is a Request carrying an array session (the "web" group's
 * StartSession), so the routes become direct handle() calls. actingAs()
 * is the session guard's onceUsingId() for the request. The stored hash is
 * the user's password hash (Laravel's fallback format; the HMAC cookie
 * format needs the guard's hashPasswordForCookie(), not ported). A failed
 * check throws the AuthenticationException that the exception handler
 * renders as a 401 or a redirect, so the cases assert on the exception and
 * its redirect.
 *
 * Left out:
 * - testItAcceptsAValidRememberCookie,
 *   testItLogsOutWhenTheRememberedSessionHashDoesNotMatch,
 *   testItIgnoresARememberCookieWithAStaleHash,
 *   testItLogsOutWhenACustomGuardRemembersTheUserWithoutCheckingTheCookieHash:
 *   Hacklar\BrowserAuth's remember cookie carries no password hash.
 * - testItUpgradesTheOldFormatPasswordHash,
 *   testItSupportsGuardsWithoutPasswordHashing: there is one (raw hash)
 *   format and no custom legacy session guard.
 */
final class AuthenticateSessionTest extends TestCase {
    private ?AuthManager<GenericUser> $auth = null;
    private string $passwordHash = '';

    <<__Override>>
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        try {
            $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
                ':memory:',
            );
            await $this->migrate($db);
            $this->auth = AuthManager::database(
                $db,
                new BcryptHasher(dict['rounds' => 4]),
                'web',
                dict[
                    'web' =>
                        shape('driver' => 'session', 'provider' => 'users'),
                ],
                dict['users' => shape('table' => 'users')],
            );
            await $test();
        } finally {
            AuthenticateSession::redirectUsing($_ ==> null);
        }
    }

    public async function testItPassesThroughWithoutASession(
    ): Awaitable<void> {
        $request = Request::create('/without-session');
        await $this->actingAs($request, '1');
        $response = await $this->middleware()->handle($request, self::ok());
        self::assertSame(200, $response->status());
    }

    public async function testItPassesThroughForGuests(): Awaitable<void> {
        $request = self::withSession();
        $response = await $this->middleware()->handle($request, self::ok());
        self::assertSame(200, $response->status());
        self::assertFalse($request->session()->has('password_hash_web'));
    }

    public async function testItPassesThroughForUsersWithoutAPassword(
    ): Awaitable<void> {
        $request = self::withSession();
        await $this->actingAs($request, '2');
        $response = await $this->middleware()->handle($request, self::ok());
        self::assertSame(200, $response->status());
        self::assertFalse($request->session()->has('password_hash_web'));
    }

    public async function testItStoresThePasswordHashInTheSession(
    ): Awaitable<void> {
        $request = self::withSession();
        await $this->actingAs($request, '1');
        $response = await $this->middleware()->handle($request, self::ok());
        self::assertSame(200, $response->status());
        self::assertSame(
            $this->passwordHash,
            $request->session()->get('password_hash_web'),
        );
    }

    public async function testItKeepsTheSessionWhenThePasswordHashMatches(
    ): Awaitable<void> {
        $request = self::withSession(dict[
            'password_hash_web' => $this->passwordHash,
            'a' => '1',
        ]);
        await $this->actingAs($request, '1');
        $response = await $this->middleware()->handle($request, self::ok());
        self::assertSame(200, $response->status());
        self::assertSame(
            $this->passwordHash,
            $request->session()->get('password_hash_web'),
        );
        self::assertSame('1', $request->session()->get('a'));
    }

    public async function testItLogsOutWhenThePasswordHashDoesNotMatch(
    ): Awaitable<void> {
        $request = self::withSession(dict[
            'password_hash_web' => 'invalid-password',
            'a' => '1',
        ]);
        await $this->actingAs($request, '1');
        $thrown = null;
        try {
            await $this->middleware()->handle($request, self::ok());
        } catch (AuthenticationException $e) {
            $thrown = $e;
        }
        self::assertNotNull($thrown);
        self::assertSame(vec['web'], $thrown?->guards());
        self::assertFalse($request->session()->has('password_hash_web'));
        self::assertFalse($request->session()->has('a'));
    }

    public async function testItRedirectsUsingTheConfiguredCallback(
    ): Awaitable<void> {
        AuthenticateSession::redirectUsing($_ ==> '/i-wanna-go-home');
        $request = self::withSession(dict[
            'password_hash_web' => 'invalid-password',
        ]);
        await $this->actingAs($request, '1');
        $thrown = null;
        try {
            await $this->middleware()->handle($request, self::ok());
        } catch (AuthenticationException $e) {
            $thrown = $e;
        }
        self::assertSame('/i-wanna-go-home', $thrown?->redirectTo($request));
    }

    private function middleware(): AuthenticateSession<GenericUser> {
        return new AuthenticateSession<GenericUser>($this->auth as nonnull);
    }

    private async function actingAs(
        Request $request,
        string $id,
    ): Awaitable<void> {
        $user = await ($this->auth as nonnull)
            ->sessionGuard(null, $request)
            ->onceUsingId($request, $id);
        self::assertNotNull($user);
    }

    private static function withSession(
        dict<string, string> $values = dict[],
    ): Request {
        $request = Request::create('/protected');
        $store = new Store('laravel_session', new ArraySessionHandler(120));
        foreach ($values as $key => $value)
            $store->put($key, $value);
        $request->setSession($store);
        return $request;
    }

    private static function ok(): \HackCompat\Handler {
        return async $_ ==> new Response('ok');
    }

    private async function migrate(Executor $db): Awaitable<void> {
        await $db->execute(Sql::raw(
            'CREATE TABLE lara_sessions (id CHAR(64) PRIMARY KEY, identity_hash CHAR(64) NOT NULL, principal TEXT NOT NULL, csrf CHAR(64) NOT NULL, expires BIGINT NOT NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE lara_remember (id CHAR(64) PRIMARY KEY, session_id CHAR(64) NOT NULL UNIQUE, salt CHAR(32) NOT NULL, identity_hash CHAR(64) NOT NULL, principal TEXT NOT NULL, expires BIGINT NOT NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE users (id INTEGER PRIMARY KEY, email TEXT NOT NULL, password TEXT NOT NULL)',
        ));
        $this->passwordHash =
            (new BcryptHasher(dict['rounds' => 4]))->make('password');
        await $db->execute(
            Sql::raw('INSERT INTO users VALUES (1, ')
                ->then(Sql::value('email'))
                ->then(Sql::raw(', '))
                ->then(Sql::value($this->passwordHash))
                ->then(Sql::raw(')')),
        );
        await $db->execute(
            Sql::raw("INSERT INTO users VALUES (2, 'email2', '')"),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_session_authenticate_session_test(
): Awaitable<void> {
    await (new AuthenticateSessionTest())->run();
}
