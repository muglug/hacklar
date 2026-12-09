namespace Hacklar\Test\Laravel\Auth;

use type Hacklar\RequestUserGuard;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\{AuthManager, AuthenticationException, GenericUser};
use type Illuminate\Auth\Middleware\Authenticate;
use type Illuminate\Contracts\Auth\Guard;
use type Illuminate\Http\{Request, Response};

/**
 * Port of laravel/framework tests/Auth/AuthenticateMiddlewareTest.php.
 *
 * Hack differences: guards are configured on the AuthManager, which
 * resolves each driver registered with extend(); the request is passed to
 * guard() and shouldUse(), since the guard a request authenticated with is
 * kept on the request. Laravel's static using() returns a middleware
 * string; here it is an instance method returning the middleware closure,
 * so the signature cases check that the named guards are tried. Backed
 * enum guard names are string enums passed where Laravel's UnitEnum is
 * accepted.
 * Left out: testItCanGenerateDefinitionViaStaticMethodForBasic
 * (AuthenticateWithBasicAuth takes a guard factory and returns a closure,
 * covered by tests/session.hack) and
 * testCustomDriverClosureBoundObjectIsAuthManager (closures are not
 * rebound to the manager). testCustomInvokableDriver passes a method of
 * the creator object, since Hack objects are not callable.
 */
final class AuthenticateMiddlewareTest extends TestCase {
    private AuthManager<GenericUser> $auth;

    public function __construct() {
        $this->auth = self::manager();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->auth = self::manager();
    }

    public async function testItCanGenerateDefinitionViaStaticMethod(
    ): Awaitable<void> {
        $this->registerAuthDriver('default', false);
        $this->registerAuthDriver('secondary', false);
        $baz = $this->registerAuthDriver('baz', true);
        $middleware = new Authenticate<GenericUser>($this->auth);
        $request = Request::create('/');

        $response = await $middleware->using('default', 'secondary', 'baz')(
            $request,
            async $_ ==> new Response('next'),
        );

        self::assertSame('next', $response->getContent());
        self::assertSame($baz, $this->auth->guard(null, $request));
    }

    public async function testDefaultUnauthenticatedThrows(): Awaitable<void> {
        $this->registerAuthDriver('default', false);

        await self::assertThrowsAsync(
            AuthenticationException::class,
            () ==> $this->authenticate(),
            'Unauthenticated.',
        );
    }

    public async function testDefaultUnauthenticatedThrowsWithGuards(
    ): Awaitable<void> {
        $this->registerAuthDriver('default', false);

        try {
            await $this->authenticate('default');
        } catch (AuthenticationException $e) {
            self::assertContains('default', $e->guards());
            return;
        }
        self::fail('No AuthenticationException was thrown.');
    }

    public async function testDefaultAuthenticatedKeepsDefaultDriver(
    ): Awaitable<void> {
        $driver = $this->registerAuthDriver('default', true);

        $request = await $this->authenticate();

        self::assertSame($driver, $this->auth->guard(null, $request));
    }

    public async function testSecondaryAuthenticatedUpdatesDefaultDriver(
    ): Awaitable<void> {
        $this->registerAuthDriver('default', false);
        $secondary = $this->registerAuthDriver('secondary', true);

        $request = await $this->authenticate('secondary');

        self::assertSame($secondary, $this->auth->guard(null, $request));
    }

    public async function testMultipleDriversUnauthenticatedThrows(
    ): Awaitable<void> {
        $this->registerAuthDriver('default', false);
        $this->registerAuthDriver('secondary', false);

        await self::assertThrowsAsync(
            AuthenticationException::class,
            () ==> $this->authenticate('default', 'secondary'),
            'Unauthenticated.',
        );
    }

    public async function testMultipleDriversUnauthenticatedThrowsWithGuards(
    ): Awaitable<void> {
        $expectedGuards = vec['default', 'secondary'];
        $this->registerAuthDriver('default', false);
        $this->registerAuthDriver('secondary', false);

        try {
            await $this->authenticate('default', 'secondary');
        } catch (AuthenticationException $e) {
            self::assertSame($expectedGuards, $e->guards());
            return;
        }
        self::fail('No AuthenticationException was thrown.');
    }

    public async function testMultipleDriversAuthenticatedUpdatesDefault(
    ): Awaitable<void> {
        $this->registerAuthDriver('default', false);
        $secondary = $this->registerAuthDriver('secondary', true);

        $request = await $this->authenticate('default', 'secondary');

        self::assertSame($secondary, $this->auth->guard(null, $request));
    }

    public function testCustomDriverStatic(): void {
        $driver = self::createAuthDriver(true);
        $this->auth->extend('custom', ($_name, $_provider) ==> $driver);

        self::assertSame($driver, $this->auth->guard('custom'));
    }

    public function testCustomInvokableDriver(): void {
        $driver = self::createAuthDriver(true);
        $creator = new CustomAuthDriver($driver);
        $this->auth->extend(
            'custom',
            ($name, $provider) ==> $creator->create($name, $provider),
        );

        self::assertSame($driver, $this->auth->guard('custom'));
    }

    public function testAuthManagerCanResolveBackedEnumGuard(): void {
        $driver = $this->registerAuthDriver('default', true);

        $guard1 = $this->auth->guard(GuardName::Default);
        $guard2 = $this->auth->guard('default');

        self::assertSame($guard1, $guard2);
        self::assertSame($driver, $guard1);
    }

    public function testShouldUseAcceptsBackedEnum(): void {
        $this->registerAuthDriver('default', true);
        $secondary = $this->registerAuthDriver('secondary', true);
        $request = Request::create('/');

        $this->auth->shouldUse($request, GuardName::Secondary);

        self::assertSame('secondary', $this->auth->getDefaultDriver($request));
        self::assertSame($secondary, $this->auth->guard(null, $request));
    }

    public function testSetDefaultDriverAcceptsBackedEnum(): void {
        $this->auth->setDefaultDriver(GuardName::Secondary);

        self::assertSame('secondary', $this->auth->getDefaultDriver());
    }

    private static function manager(): AuthManager<GenericUser> {
        return new AuthManager<GenericUser>(
            'default',
            dict[
                'default' => shape('driver' => 'default'),
                'secondary' => shape('driver' => 'secondary'),
                'baz' => shape('driver' => 'baz'),
                'custom' => shape('driver' => 'custom'),
            ],
        );
    }

    private function registerAuthDriver(
        string $name,
        bool $authenticated,
    ): Guard<GenericUser> {
        $driver = self::createAuthDriver($authenticated);
        $this->auth->extend($name, ($_name, $_provider) ==> $driver);
        return $driver;
    }

    private static function createAuthDriver(
        bool $authenticated,
    ): Guard<GenericUser> {
        return new RequestUserGuard<GenericUser>(
            async $_request ==>
                $authenticated ? new GenericUser(dict['id' => 1]) : null,
            $user ==> (string)$user->getAuthIdentifier(),
        );
    }

    // Run the middleware for the guards, returning the request the next
    // handler received.
    private async function authenticate(string ...$guards): Awaitable<Request> {
        $request = Request::create('/');
        $nextParam = new \HH\Lib\Ref<?Request>(null);
        await (new Authenticate<GenericUser>($this->auth))->handle(
            $request,
            async $param ==> {
                $nextParam->value = $param;
                return new Response('');
            },
            ...$guards
        );
        self::assertSame($request, $nextParam->value);
        return $request;
    }
}

final class CustomAuthDriver {
    public function __construct(private Guard<GenericUser> $driver) {}

    public function create(
        string $_name,
        mixed $_provider,
    ): Guard<GenericUser> {
        return $this->driver;
    }
}

enum GuardName: string as string {
    Default = 'default';
    Secondary = 'secondary';
}

<<__EntryPoint>>
async function laravel_auth_authenticate_middleware_test(): Awaitable<void> {
    await (new AuthenticateMiddlewareTest())->run();
}
