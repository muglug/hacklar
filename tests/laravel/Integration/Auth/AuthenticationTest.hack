namespace Hacklar\Test\Laravel\Integration\Auth;

use type Hacklar\{BrowserAuth, Executor, Sql};
use type Illuminate\Auth\{
    DatabaseUserProvider,
    GenericUser,
    SessionGuard,
    SessionGuardEvent,
};
use type Illuminate\Auth\Events\{
    Attempting,
    Authenticated,
    Failed,
    Login,
    Logout,
    OtherDeviceLogout,
    Validated,
};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Foundation\Application;
use type Illuminate\Hashing\BcryptHasher;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\UrlGenerator;

/**
 * Port of laravel/framework tests/Integration/Auth/AuthenticationTest.php.
 *
 * Hack differences: the web guard is a SessionGuard over a
 * DatabaseUserProvider and Hacklar\BrowserAuth on an in-memory SQLite
 * database (the users table has username, email, password and is_active);
 * routes call the guard with their request. Event::fake() becomes a typed
 * dispatcher that records the guard's events. attempt() and
 * loginUsingId() return the login response, null on failure. basic()
 * failures are a 401 HttpError the handler renders.
 * Left out: the password_hash_web session assertion of
 * testLoggingInSucceedsViaAttempt and the remember-token cases
 * (testLoggingInOutViaAttemptRemembering,
 * testLoggingInOutCurrentDeviceViaRemembering,
 * testAuthViaAttemptRemembering): BrowserAuth keeps sessions and remember
 * tokens in its own tables, not on the user row; the dispatcher cases
 * (testDispatcherChangesIfThereIsOneOnTheAuthGuard,
 * testDispatcherChangesIfThereIsOneOnTheCustomAuthGuard,
 * testHasNoProblemIfThereIsNoDispatchingTheAuthCustomGuard): each guard
 * takes its own typed dispatcher, so the manager does not swap one in.
 */
final class AuthenticationTest extends \Illuminate\Foundation\Testing\TestCase {
    private ?SessionGuard<GenericUser> $guard = null;
    private vec<SessionGuardEvent<GenericUser>> $events = vec[];
    private ?Executor $db = null;

    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = Application::configure((string)\sys_get_temp_dir())->create();
        $app->instance<UrlGenerator>(
            new UrlGenerator('http://localhost', \HH\Lib\Str\repeat('k', 32)),
        );
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        await self::migrate($db);
        $this->db = $db;
        $provider = new DatabaseUserProvider(
            $db,
            new BcryptHasher(dict['rounds' => 4]),
            'users',
            'id',
            'password',
            keyset['id', 'email', 'is_active'],
        );
        $guard = SessionGuard::withProvider<GenericUser>(
            new BrowserAuth($db),
            $provider,
            $user ==> $user->getAuthIdentifier(),
        );
        $this->events = vec[];
        $dispatcher = new Dispatcher<SessionGuardEvent<GenericUser>>();
        $dispatcher->listen(async $event ==> {
            $this->events[] = $event;
        });
        $guard->setDispatcher($dispatcher);
        $this->guard = $guard;

        $router = $app->router();
        $router->get('/basic', async $request ==> {
            await $guard->basic($request);
            return self::userJson(await $guard->user($request));
        });
        $router->get('/basicWithCondition', async $request ==> {
            await $guard->basic($request, 'email', dict['is_active' => '1']);
            return self::userJson(await $guard->user($request));
        });
        return $app;
    }

    private function guard(): SessionGuard<GenericUser> {
        return $this->guard as nonnull;
    }

    public async function testBasicAuthProtectsRoute(): Awaitable<void> {
        (await $this->get('/basic'))->assertStatus(401);
    }

    public async function testBasicAuthPassesOnCorrectCredentials(
    ): Awaitable<void> {
        $response =
            await $this->get('/basic', self::basic('email', 'password'));
        $response->assertStatus(200);
        self::assertSame(
            'email',
            ($response->json() as dict<_, _>)['email'] ?? null,
        );
    }

    public async function testBasicAuthRespectsAdditionalConditions(
    ): Awaitable<void> {
        (
            await $this->get(
                '/basicWithCondition',
                self::basic('email2', 'password'),
            )
        )->assertStatus(401);
        (
            await $this->get(
                '/basicWithCondition',
                self::basic('email', 'password'),
            )
        )->assertStatus(200);
    }

    public async function testBasicAuthFailsOnWrongCredentials(
    ): Awaitable<void> {
        (await $this->get('/basic', self::basic('email', 'wrong_password')))
            ->assertStatus(401);
    }

    public async function testLoggingInFailsViaAttempt(): Awaitable<void> {
        $request = new Request('POST', '/login');
        $credentials = dict['email' => 'wrong', 'password' => 'password'];

        self::assertNull(await $this->guard()->attempt($request, $credentials));
        self::assertFalse(await $this->guard()->check($request));
        self::assertNull(await $this->guard()->user($request));

        $attempting = $this->find($e ==> $e is Attempting ? $e : null);
        self::assertSame('web', $attempting?->guard);
        self::assertSame($credentials, $attempting?->credentials);
        self::assertNull($this->find($e ==> $e is Validated<_> ? $e : null));
        $failed = $this->find($e ==> $e is Failed<_> ? $e : null);
        self::assertSame('web', $failed?->guard);
        self::assertSame($credentials, $failed?->credentials);
        self::assertNull($failed?->user);
    }

    public async function testLoggingInSucceedsViaAttempt(): Awaitable<void> {
        $request = new Request('POST', '/login');
        $credentials = dict['email' => 'email', 'password' => 'password'];

        self::assertNotNull(
            await $this->guard()->attempt($request, $credentials),
        );
        self::assertInstanceOf(
            GenericUser::class,
            await $this->guard()->user($request),
        );
        self::assertTrue(await $this->guard()->check($request));

        self::assertSame(
            $credentials,
            $this->find($e ==> $e is Attempting ? $e : null)?->credentials,
        );
        $validated = $this->find($e ==> $e is Validated<_> ? $e : null);
        self::assertSame('web', $validated?->guard);
        self::assertSame('1', $validated?->user?->getAuthIdentifier());
        $login = $this->find($e ==> $e is Login<_> ? $e : null);
        self::assertSame('web', $login?->guard);
        self::assertSame('1', $login?->user?->getAuthIdentifier());
        $authenticated = $this->find($e ==> $e is Authenticated<_> ? $e : null);
        self::assertSame('web', $authenticated?->guard);
        self::assertSame('1', $authenticated?->user?->getAuthIdentifier());
    }

    public async function testLoggingInUsingId(): Awaitable<void> {
        $request = new Request('POST', '/login');
        await $this->guard()->loginUsingId($request, '1');
        self::assertSame(
            '1',
            (await $this->guard()->user($request))?->getAuthIdentifier(),
        );
        self::assertNull(
            await $this->guard()
                ->loginUsingId(new Request('POST', '/'), '1000'),
        );
    }

    // The logout request carries a BrowserAuth session cookie and its CSRF
    // token, as a browser's next request after logging in would.
    public async function testLoggingOut(): Awaitable<void> {
        $token = \HH\Lib\Str\repeat('a', 64);
        $csrf = await BrowserAuth::issue($this->db as nonnull, '1', $token, 60);
        $request = new Request(
            'POST',
            '/logout',
            '',
            dict['x-csrf-token' => $csrf],
            dict['__Host-lara' => $token],
        );
        self::assertSame(
            '1',
            (await $this->guard()->user($request))?->getAuthIdentifier(),
        );

        await $this->guard()->logout($request);

        self::assertNull(await $this->guard()->user($request));
        $logout = $this->find($e ==> $e is Logout<_> ? $e : null);
        self::assertSame('web', $logout?->guard);
        self::assertSame('1', $logout?->user?->getAuthIdentifier());
    }

    public async function testLoggingOutOtherDevices(): Awaitable<void> {
        $request = new Request('POST', '/login');
        await $this->guard()->loginUsingId($request, '1');

        $user = await $this->guard()->logoutOtherDevices($request, 'password');

        self::assertSame('1', $user?->getAuthIdentifier());
        $event = $this->find($e ==> $e is OtherDeviceLogout<_> ? $e : null);
        self::assertSame('web', $event?->guard);
        self::assertSame('1', $event?->user?->getAuthIdentifier());
    }

    public async function testPasswordMustBeValidToLogOutOtherDevices(
    ): Awaitable<void> {
        $request = new Request('POST', '/login');
        await $this->guard()->loginUsingId($request, '1');

        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> $this->guard()
                ->logoutOtherDevices($request, 'adifferentpassword'),
            'The given password does not match the current password.',
        );
    }

    // The first recorded event of the given class.
    private function find<T>(
        (function(SessionGuardEvent<GenericUser>): ?T) $match,
    ): ?T {
        foreach ($this->events as $event) {
            $found = $match($event);
            if ($found is nonnull) return $found;
        }
        return null;
    }

    private static function basic(
        string $user,
        string $password,
    ): dict<string, string> {
        return dict[
            'Authorization' => 'Basic '.\base64_encode($user.':'.$password),
        ];
    }

    private static function userJson(?GenericUser $user): Response {
        return Response::json(dict[
            'id' => $user?->getAuthIdentifier(),
            'email' => $user?->getAttribute('email'),
            'username' => $user?->getAttribute('username'),
        ]);
    }

    private static async function migrate(Executor $db): Awaitable<void> {
        await $db->execute(Sql::raw(
            'CREATE TABLE lara_sessions (id CHAR(64) PRIMARY KEY, identity_hash CHAR(64) NOT NULL, principal TEXT NOT NULL, csrf CHAR(64) NOT NULL, expires BIGINT NOT NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE lara_remember (id CHAR(64) PRIMARY KEY, session_id CHAR(64) NOT NULL UNIQUE, salt CHAR(32) NOT NULL, identity_hash CHAR(64) NOT NULL, principal TEXT NOT NULL, expires BIGINT NOT NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE users (id INTEGER PRIMARY KEY, username TEXT NOT NULL, email TEXT NOT NULL, password TEXT NOT NULL, is_active INTEGER NOT NULL DEFAULT 0)',
        ));
        $hasher = new BcryptHasher(dict['rounds' => 4]);
        foreach (
            vec[
                tuple(1, 'username', 'email', 1),
                tuple(2, 'username2', 'email2', 0),
            ] as list($id, $username, $email, $active)
        ) {
            await $db->execute(
                Sql::raw('INSERT INTO users VALUES (')
                    ->then(Sql::value($id))
                    ->then(Sql::raw(', '))
                    ->then(Sql::value($username))
                    ->then(Sql::raw(', '))
                    ->then(Sql::value($email))
                    ->then(Sql::raw(', '))
                    ->then(Sql::value($hasher->make('password')))
                    ->then(Sql::raw(', '))
                    ->then(Sql::value($active))
                    ->then(Sql::raw(')')),
            );
        }
    }
}

<<__EntryPoint>>
async function laravel_integration_auth_authentication_test(): Awaitable<void> {
    await (new AuthenticationTest())->run();
}
