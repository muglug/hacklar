namespace Hacklar\Test\Laravel\Integration\Support;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Support\Facades\AuthBinding;
use type HH\Lib\Ref;
use type Illuminate\Auth\AuthManager;
use type Illuminate\Container\Container;
use type Illuminate\Support\Facades\{Auth, Facade};

/**
 * Port of laravel/framework tests/Integration/Support/FacadesTest.php.
 *
 * The 'auth' service is the AuthBinding entry the Auth facade resolves
 * (the container cannot key the generic auth factory by its full type),
 * bound as a singleton over an AuthManager<nonnull>, as the facade's
 * factory type is invariant; $this->app->make('auth') is
 * make<AuthBinding>(). The resolved flag is a Ref rather than $_SERVER.
 *
 * Left out:
 * - testDefaultAliases: class aliases are PHP-only.
 */
final class FacadesTest extends TestCase {
    private Container $app;

    public function __construct() {
        $this->app = self::application();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->app = self::application();
        Facade::clearResolvedInstances();
        Facade::setFacadeApplication($this->app);
    }

    <<__Override>>
    protected function tearDown(): void {
        Facade::clearResolvedInstances();
        Facade::setFacadeApplication(null);
    }

    private static function application(): Container {
        $app = new Container();
        $app->singleton<AuthBinding>(
            $_ ==> new AuthBinding(new AuthManager<
                \Illuminate\Auth\GenericUser,
            >('web', dict['web' => shape('driver' => 'session')])),
        );
        return $app;
    }

    public function testFacadeResolvedCanResolveCallback(): void {
        $authResolved = new Ref(false);
        Auth::resolved(($auth, $app) ==> {
            self::assertInstanceOf(AuthManager::class, $auth);
            self::assertSame($this->app, $app);
            $authResolved->value = true;
        });

        self::assertFalse($authResolved->value);

        $this->app->make<AuthBinding>();

        self::assertTrue($authResolved->value);
    }

    public function testFacadeResolvedCanResolveCallbackAfterAccessRootHasBeenResolved(
    ): void {
        $this->app->make<AuthBinding>();

        $authResolved = new Ref(false);
        self::assertFalse($authResolved->value);

        Auth::resolved(($_auth, $_app) ==> {
            $authResolved->value = true;
        });

        self::assertTrue($authResolved->value);
    }
}

<<__EntryPoint>>
async function laravel_integration_support_facades_test(): Awaitable<void> {
    await (new FacadesTest())->run();
}
