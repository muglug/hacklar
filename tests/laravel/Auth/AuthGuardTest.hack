namespace Hacklar\Test\Laravel\Auth;

use type Hacklar\{BrowserAuth, Executor, HttpError, Sql};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\{SessionGuard, SessionGuardEvent};
use type Illuminate\Auth\Events\Failed;
use type Illuminate\Contracts\Auth\UserProvider;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Http\Request;

/**
 * Port of laravel/framework tests/Auth/AuthGuardTest.php.
 *
 * Hack differences: the guard is shared by concurrent requests, so every
 * call takes the request and the user is cached on it; sessions and
 * remember tokens are Hacklar\BrowserAuth rows (an in-memory SQLite
 * database here) rather than a session store and cookie jar. attempt(),
 * basic() and loginUsingId() return the login response (null on failure)
 * where Laravel returns true or null; a failed basic() throws a 401
 * HttpError carrying WWW-Authenticate. The provider is a recording double.
 * Left out: testBasicWithExtraArrayConditions (credentials are
 * dict<string, string>); testAuthenticateReturnsUserWhenUserIsNotNull and
 * testAuthenticateThrowsWhenUserIsNull (authenticate() is the middleware
 * form here; requireUser() is covered instead); the login session-key,
 * password-hash and remember-token cases
 * (testLoginStoresIdentifierInSession, testLoginStoresPasswordHashInSession,
 * testLoginWithGenericUserWithoutPasswordDoesNotStorePasswordHash,
 * testLoginWithUserWithoutPasswordRemovesPreviousPasswordHash,
 * testLoginMethodQueuesCookieWhenRemembering*,
 * testLoginMethodCreatesRememberTokenIfOneDoesntExist,
 * testUserUsesRememberCookieIfItExists,
 * testUserReturnsNullWhenRememberCookie*,
 * testUserReturnsNullWhenRecallerUserHasNullPassword,
 * testHashPasswordForCookieAcceptsNullPassword) and the logout cookie
 * cases (testLogout*, testLogoutCurrentDevice*): BrowserAuth owns the
 * session rows and cookies, covered by tests/session.hack;
 * testSessionGuardIsMacroable (no macros); testUserIsSetToRetrievedUser
 * (Mockery-only).
 * The wildcard groups above, by name:
 * testLogoutRemovesSessionTokenAndRememberMeCookie,
 * testLogoutDoesNotEnqueueRememberMeCookieForDeletionIfCookieDoesntExist,
 * testLogoutFiresLogoutEvent,
 * testLogoutDoesNotSetRememberTokenIfNotPreviouslySet,
 * testLogoutCurrentDeviceRemovesRememberMeCookie,
 * testLogoutCurrentDeviceDoesNotEnqueueRememberMeCookieForDeletionIfCookieDoesntExist,
 * testLogoutCurrentDeviceFiresLogoutEvent,
 * testLoginMethodQueuesCookieWhenRememberingAndAllowsOverride,
 * testUserReturnsNullWhenRememberCookieTokenDoesNotMatchAnyUser,
 * testUserReturnsNullWhenRememberCookieHasEmptyToken.
 */
final class AuthGuardTest extends TestCase {
    public async function testBasicReturnsNullOnValidAttempt(
    ): Awaitable<void> {
        list($guard, $provider) = await self::guard();
        $request = self::basicRequest('foo@bar.com', 'secret');

        $response = await $guard->basic($request);

        self::assertNotNull($response);
        self::assertSame(
            dict['email' => 'foo@bar.com', 'password' => 'secret'],
            $provider->lastCredentials,
        );
        self::assertTrue($guard->hasUser($request));
    }

    public async function testBasicReturnsNullWhenAlreadyLoggedIn(
    ): Awaitable<void> {
        list($guard, $provider) = await self::guard();
        $request = self::basicRequest('foo@bar.com', 'secret');
        await $guard->setUser($request, new GuardTestUser('foo@bar.com'));

        self::assertNull(await $guard->basic($request));
        self::assertNull($provider->lastCredentials);
    }

    public async function testBasicReturnsResponseOnFailure(): Awaitable<void> {
        list($guard, $_) = await self::guard();
        $request = self::basicRequest('foo@bar.com', 'wrong');

        try {
            await $guard->basic($request);
            self::fail('A failed basic attempt must throw');
        } catch (HttpError $error) {
            self::assertSame(401, $error->status);
            self::assertSame(
                'Basic',
                $error->headers['WWW-Authenticate'] ?? null,
            );
        }
    }

    public async function testBasicWithExtraConditions(): Awaitable<void> {
        list($guard, $provider) = await self::guard();
        $request = self::basicRequest('foo@bar.com', 'secret');

        await $guard->basic($request, 'email', dict['active' => '1']);

        self::assertSame(
            dict[
                'email' => 'foo@bar.com',
                'password' => 'secret',
                'active' => '1',
            ],
            $provider->lastCredentials,
        );
    }

    public async function testAttemptCallsRetrieveByCredentials(
    ): Awaitable<void> {
        list($guard, $provider) = await self::guard();
        $events = self::events($guard);

        await $guard->attempt(
            new Request('POST', '/login'),
            dict['email' => 'missing@bar.com'],
        );

        self::assertSame(
            dict['email' => 'missing@bar.com'],
            $provider->lastCredentials,
        );
        self::assertSame(vec['Attempting', 'Failed'], $events->value);
    }

    public async function testAttemptReturnsUserInterface(): Awaitable<void> {
        list($guard, $_) = await self::guard();
        $events = self::events($guard);
        $request = new Request('POST', '/login');

        $response = await $guard->attempt($request, self::valid());

        self::assertNotNull($response);
        self::assertSame(
            vec['Attempting', 'Validated', 'Login', 'Authenticated'],
            $events->value,
        );
        self::assertSame('foo@bar.com', $request->principal);
    }

    public async function testAttemptReturnsFalseIfUserNotGiven(
    ): Awaitable<void> {
        list($guard, $_) = await self::guard();
        self::assertNull(
            await $guard->attempt(
                new Request('POST', '/login'),
                dict['email' => 'missing@bar.com', 'password' => 'secret'],
            ),
        );
    }

    public async function testAttemptAndWithCallbacks(): Awaitable<void> {
        list($guard, $_) = await self::guard();
        $seen = new \HH\Lib\Ref(vec[]);

        $denied = await $guard->attemptWhen(
            new Request('POST', '/login'),
            self::valid(),
            async $user ==> {
                $seen->value[] = $user->id;
                return false;
            },
        );
        $allowed = await $guard->attemptWhen(
            new Request('POST', '/login'),
            self::valid(),
            async $user ==> {
                $seen->value[] = $user->id;
                return true;
            },
        );
        $wrong = await $guard->attemptWhen(
            new Request('POST', '/login'),
            dict['email' => 'foo@bar.com', 'password' => 'wrong'],
            async $user ==> {
                $seen->value[] = $user->id;
                return true;
            },
        );

        self::assertNull($denied);
        self::assertNotNull($allowed);
        self::assertNull($wrong);
        self::assertSame(vec['foo@bar.com', 'foo@bar.com'], $seen->value);
    }

    public async function testAttemptRehashesPasswordWhenRequired(
    ): Awaitable<void> {
        list($guard, $provider) = await self::guard();
        await $guard->attempt(new Request('POST', '/login'), self::valid());
        self::assertSame(1, $provider->rehashes);
    }

    public async function testAttemptDoesntRehashPasswordWhenDisabled(
    ): Awaitable<void> {
        list($guard, $provider) = await self::guard(false);
        await $guard->attempt(new Request('POST', '/login'), self::valid());
        self::assertSame(0, $provider->rehashes);
    }

    public async function testLoginFiresLoginAndAuthenticatedEvents(
    ): Awaitable<void> {
        list($guard, $_) = await self::guard();
        $events = self::events($guard);

        await $guard->login(
            new Request('POST', '/login'),
            new GuardTestUser('foo@bar.com'),
        );

        self::assertSame(vec['Login', 'Authenticated'], $events->value);
    }

    public async function testFailedAttemptFiresFailedEvent(): Awaitable<void> {
        list($guard, $_) = await self::guard();
        $failed = new \HH\Lib\Ref(vec[]);
        $dispatcher = new Dispatcher<SessionGuardEvent<GuardTestUser>>();
        $dispatcher->listen(async $event ==> {
            if ($event is Failed<_>) $failed->value[] = $event->credentials;
        });
        $guard->setDispatcher($dispatcher);
        $credentials = dict['email' => 'foo@bar.com', 'password' => 'wrong'];

        await $guard->attempt(new Request('POST', '/login'), $credentials);

        self::assertSame(vec[$credentials], $failed->value);
    }

    public async function testSetUserFiresAuthenticatedEvent(
    ): Awaitable<void> {
        list($guard, $_) = await self::guard();
        $events = self::events($guard);
        await $guard->setUser(
            new Request('GET', '/'),
            new GuardTestUser('foo@bar.com'),
        );
        self::assertSame(vec['Authenticated'], $events->value);
    }

    public async function testRequireUserThrowsWhenUserIsNull(
    ): Awaitable<void> {
        list($guard, $_) = await self::guard();
        await self::assertThrowsAsync(
            HttpError::class,
            () ==> $guard->requireUser(new Request('GET', '/')),
        );
    }

    public async function testHasUserReturnsTrueWhenUserIsNotNull(
    ): Awaitable<void> {
        list($guard, $_) = await self::guard();
        $request = new Request('GET', '/');
        await $guard->setUser($request, new GuardTestUser('foo@bar.com'));
        self::assertTrue($guard->hasUser($request));
    }

    public async function testHasUserReturnsFalseWhenUserIsNull(
    ): Awaitable<void> {
        list($guard, $_) = await self::guard();
        self::assertFalse($guard->hasUser(new Request('GET', '/')));
    }

    public async function testIsAuthedReturnsTrueWhenUserIsNotNull(
    ): Awaitable<void> {
        list($guard, $_) = await self::guard();
        $request = new Request('GET', '/');
        await $guard->setUser($request, new GuardTestUser('foo@bar.com'));
        self::assertTrue(await $guard->check($request));
        self::assertFalse(await $guard->guest($request));
    }

    public async function testIsAuthedReturnsFalseWhenUserIsNull(
    ): Awaitable<void> {
        list($guard, $_) = await self::guard();
        $request = new Request('GET', '/');
        self::assertFalse(await $guard->check($request));
        self::assertTrue(await $guard->guest($request));
    }

    public async function testUserMethodReturnsCachedUser(): Awaitable<void> {
        list($guard, $_) = await self::guard();
        $request = new Request('GET', '/');
        $user = new GuardTestUser('foo@bar.com');
        await $guard->setUser($request, $user);
        self::assertSame($user, await $guard->user($request));
        self::assertSame($user, $guard->getUser($request));
    }

    public async function testNullIsReturnedForUserIfNoUserFound(
    ): Awaitable<void> {
        list($guard, $_) = await self::guard();
        self::assertNull(await $guard->user(new Request('GET', '/')));
    }

    public async function testLoginUsingIdLogsInWithUser(): Awaitable<void> {
        list($guard, $_) = await self::guard();
        $request = new Request('POST', '/login');
        $result = await $guard->loginUsingId($request, 'foo@bar.com');
        self::assertSame('foo@bar.com', ($result[0] ?? null)?->id);
        self::assertSame('foo@bar.com', $request->principal);
    }

    public async function testLoginUsingIdFailure(): Awaitable<void> {
        list($guard, $_) = await self::guard();
        $request = new Request('POST', '/login');
        self::assertNull(await $guard->loginUsingId($request, 'missing'));
        self::assertFalse($guard->hasUser($request));
    }

    public async function testOnceUsingIdSetsUser(): Awaitable<void> {
        list($guard, $_) = await self::guard();
        $request = new Request('GET', '/');
        $user = await $guard->onceUsingId($request, 'foo@bar.com');
        self::assertSame('foo@bar.com', $user?->id);
        self::assertSame($user, await $guard->user($request));
    }

    public async function testOnceUsingIdFailure(): Awaitable<void> {
        list($guard, $_) = await self::guard();
        self::assertNull(
            await $guard->onceUsingId(new Request('GET', '/'), 'missing'),
        );
    }

    public async function testLoginOnceSetsUser(): Awaitable<void> {
        list($guard, $_) = await self::guard();
        $request = new Request('GET', '/');
        self::assertTrue(await $guard->once($request, self::valid()));
        self::assertSame('foo@bar.com', (await $guard->user($request))?->id);
    }

    public async function testLoginOnceFailure(): Awaitable<void> {
        list($guard, $_) = await self::guard();
        $request = new Request('GET', '/');
        self::assertFalse(
            await $guard->once(
                $request,
                dict['email' => 'foo@bar.com', 'password' => 'wrong'],
            ),
        );
        self::assertNull(await $guard->user($request));
    }

    public async function testForgetUserSetsUserToNull(): Awaitable<void> {
        list($guard, $_) = await self::guard();
        $request = new Request('GET', '/');
        await $guard->setUser($request, new GuardTestUser('foo@bar.com'));
        $guard->forgetUser($request);
        self::assertNull($guard->getUser($request));
    }

    private static function valid(): dict<string, string> {
        return dict['email' => 'foo@bar.com', 'password' => 'secret'];
    }

    private static function basicRequest(
        string $user,
        string $password,
    ): Request {
        return new Request(
            'GET',
            '/',
            '',
            dict[
                'Authorization' => 'Basic '.\base64_encode($user.':'.$password),
            ],
        );
    }

    // Records the class names of the events the guard fires.
    private static function events(
        SessionGuard<GuardTestUser> $guard,
    ): \HH\Lib\Ref<vec<string>> {
        $names = new \HH\Lib\Ref(vec[]);
        $dispatcher = new Dispatcher<SessionGuardEvent<GuardTestUser>>();
        $dispatcher->listen(async $event ==> {
            $class = \get_class($event);
            $names->value[] = \HH\Lib\Str\slice(
                $class,
                (\HH\Lib\Str\search_last($class, '\\') ?? -1) + 1,
            );
        });
        $guard->setDispatcher($dispatcher);
        return $names;
    }

    private static async function guard(
        bool $rehashOnLogin = true,
    ): Awaitable<(SessionGuard<GuardTestUser>, GuardTestUserProvider)> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        await self::migrate($db);
        $provider = new GuardTestUserProvider();
        return tuple(
            SessionGuard::withProvider<GuardTestUser>(
                new BrowserAuth($db),
                $provider,
                $user ==> $user->id,
                '/login',
                'web',
                $rehashOnLogin,
            ),
            $provider,
        );
    }

    private static async function migrate(Executor $db): Awaitable<void> {
        await $db->execute(Sql::raw(
            'CREATE TABLE lara_sessions (id CHAR(64) PRIMARY KEY, identity_hash CHAR(64) NOT NULL, principal TEXT NOT NULL, csrf CHAR(64) NOT NULL, expires BIGINT NOT NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE lara_remember (id CHAR(64) PRIMARY KEY, session_id CHAR(64) NOT NULL UNIQUE, salt CHAR(32) NOT NULL, identity_hash CHAR(64) NOT NULL, principal TEXT NOT NULL, expires BIGINT NOT NULL)',
        ));
    }
}

final class GuardTestUser
    implements \Illuminate\Contracts\Auth\Authenticatable {
    public function __construct(public string $id) {}

    public function getAuthIdentifierName(): string {
        return 'id';
    }

    public function getAuthIdentifier(): string {
        return $this->id;
    }

    public function getAuthPasswordName(): string {
        return 'password';
    }

    public function getAuthPassword(): ?string {
        return null;
    }
}

// The one known user is foo@bar.com with the password "secret".
final class GuardTestUserProvider implements UserProvider<GuardTestUser> {
    public ?dict<string, string> $lastCredentials = null;
    public int $rehashes = 0;

    public async function retrieveById(
        string $identifier,
    ): Awaitable<?GuardTestUser> {
        return $identifier === 'foo@bar.com'
            ? new GuardTestUser($identifier)
            : null;
    }

    public function retrieveByCredentials(
        dict<string, string> $credentials,
    ): Awaitable<?GuardTestUser> {
        $this->lastCredentials = $credentials;
        return $this->retrieveById($credentials['email'] ?? '');
    }

    public async function validateCredentials(
        GuardTestUser $_user,
        dict<string, string> $credentials,
    ): Awaitable<bool> {
        return ($credentials['password'] ?? '') === 'secret';
    }

    public async function rehashPasswordIfRequired(
        GuardTestUser $_user,
        dict<string, string> $_credentials,
        bool $_force = false,
    ): Awaitable<void> {
        $this->rehashes++;
    }
}

<<__EntryPoint>>
async function laravel_auth_auth_guard_test(): Awaitable<void> {
    await (new AuthGuardTest())->run();
}
