namespace Hacklar\Test\Laravel\Integration\Auth;

use type HackCompat\Notifications\NotifiableEntity;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\Events\PasswordResetLinkSent;
use type Illuminate\Auth\Notifications\ResetPassword;
use type Illuminate\Auth\Passwords\{CacheTokenRepository, PasswordBroker};
use type Illuminate\Cache\{ArrayStore, Repository};
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Auth\UserProvider;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Foundation\Application;
use type Illuminate\Hashing\BcryptHasher;
use type Illuminate\Http\Response;
use type Illuminate\Routing\UrlGenerator;
use type Illuminate\Support\Facades\Facade;

/**
 * Shared set-up for the ports of ForgotPasswordTest and
 * ForgotPasswordWithoutDefaultRoutesTest. Laravel's Testbench application
 * with a users table and the default password broker becomes an
 * Application whose routes the reset link is built from, and a
 * PasswordBroker over an in-memory user provider and a
 * CacheTokenRepository on an array store; Password::broker() is that
 * broker. Sleep::fake() becomes a zero timebox duration.
 */
abstract class ForgotPasswordTestCase extends TestCase {
    protected ?ForgotPasswordTestUser $user = null;
    protected ?PasswordBroker<ForgotPasswordTestUser> $broker = null;
    protected vec<PasswordResetLinkSent<ForgotPasswordTestUser>> $events =
        vec[];

    // The routes the test defines.
    abstract protected function defineRoutes(
        \Illuminate\Routing\Router $router,
    ): void;

    <<__Override>>
    protected function setUp(): void {
        $app = new Application((string)\sys_get_temp_dir());
        $app->instance<UrlGenerator>(
            new UrlGenerator('http://localhost', \HH\Lib\Str\repeat('k', 32)),
        );
        $this->defineRoutes($app->router());
        Container::setInstance($app);
        Facade::clearResolvedInstances();
        Facade::setFacadeApplication($app);

        $user = new ForgotPasswordTestUser(1, 'taylor@laravel.com');
        $this->user = $user;
        $this->events = vec[];
        $events =
            new Dispatcher<PasswordResetLinkSent<ForgotPasswordTestUser>>();
        $events->listen(async $event ==> {
            $this->events[] = $event;
        });
        $this->broker = new PasswordBroker<ForgotPasswordTestUser>(
            new CacheTokenRepository(
                new Repository(new ArrayStore()),
                new BcryptHasher(dict['rounds' => 4]),
                \HH\Lib\Str\repeat('k', 32),
            ),
            new ForgotPasswordTestUsers($user),
            $events,
            null,
            0,
        );
    }

    <<__Override>>
    protected function tearDown(): void {
        ResetPassword::$createUrlCallback = null;
        ResetPassword::$toMailCallback = null;
        Facade::clearResolvedInstances();
        Facade::setFacadeApplication(null);
        Container::setInstance(null);
    }

    protected static function route(
        string $name,
        dict<string, string> $parameters = dict[],
    ): string {
        return Container::getInstance()
            ->get<Application>()
            ->route($name, $parameters);
    }

    protected static function ok(): Response {
        return new Response('Reset password!');
    }

    protected function user(): ForgotPasswordTestUser {
        return $this->user as nonnull;
    }

    protected function broker(): PasswordBroker<ForgotPasswordTestUser> {
        return $this->broker as nonnull;
    }
}

final class ForgotPasswordTestUser
    implements NotifiableEntity, \Illuminate\Contracts\Auth\CanResetPassword {
    use \Illuminate\Notifications\RoutesNotifications;
    use \Illuminate\Auth\Passwords\CanResetPassword;

    public function __construct(public int $id, public string $email) {}

    public function getEmailForPasswordReset(): string {
        return $this->email;
    }

    public function routeNotificationFor(
        string $driver,
        ?\Illuminate\Notifications\Notification $_notification = null,
    ): mixed {
        return $driver === 'mail' ? $this->email : null;
    }
}

final class ForgotPasswordTestUsers
    implements UserProvider<ForgotPasswordTestUser> {
    public function __construct(private ForgotPasswordTestUser $user) {}

    public async function retrieveById(
        string $identifier,
    ): Awaitable<?ForgotPasswordTestUser> {
        return (string)$this->user->id === $identifier ? $this->user : null;
    }

    public async function retrieveByCredentials(
        dict<string, string> $credentials,
    ): Awaitable<?ForgotPasswordTestUser> {
        return ($credentials['email'] ?? null) === $this->user->email
            ? $this->user
            : null;
    }

    public async function validateCredentials(
        ForgotPasswordTestUser $_user,
        dict<string, string> $_credentials,
    ): Awaitable<bool> {
        return false;
    }

    public async function rehashPasswordIfRequired(
        ForgotPasswordTestUser $_user,
        dict<string, string> $_credentials,
        bool $_force = false,
    ): Awaitable<void> {}
}
