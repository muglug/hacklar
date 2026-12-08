namespace Hacklar\Test\Laravel\Session;

use type Hacklar\SessionSerialization;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Config\Repository as Config;
use type Illuminate\Foundation\Application;
use type Illuminate\Session\{SessionManager, SessionServiceProvider};
use type Illuminate\Session\Middleware\StartSession;

/**
 * Hack-only cases for Illuminate\Session\SessionServiceProvider, which
 * upstream covers only through the application's boot: the provider binds
 * the session manager from the "session" config and the StartSession
 * middleware.
 */
final class SessionServiceProviderTest extends TestCase {
    public function testProviderBindsTheManagerFromTheSessionConfig(): void {
        $app = Application::configure((string)\sys_get_temp_dir())
            ->withServices($services ==> {
                $services->instance<Config>(new Config(dict[
                    'session' => dict[
                        'driver' => 'array',
                        'lifetime' => 30,
                        'cookie' => 'app_session',
                        'serialization' => 'json',
                        'lottery' => vec[2, 100],
                        'same_site' => 'strict',
                        'secure' => true,
                    ],
                ]));
            })
            ->create();
        $app->register(new SessionServiceProvider($app));

        $manager = $app->service<SessionManager>();
        self::assertSame('array', $manager->getDefaultDriver());
        $config = $manager->getSessionConfig();
        self::assertSame(30, $config['lifetime'] ?? null);
        self::assertSame('app_session', $config['cookie'] ?? null);
        self::assertSame(
            SessionSerialization::JSON,
            $config['serialization'] ?? null,
        );
        self::assertSame(tuple(2, 100), $config['lottery'] ?? null);
        $options = $config['cookie_options'] ?? shape();
        self::assertSame('Strict', $options['same_site'] ?? null);
        self::assertTrue($options['secure'] ?? false);
        self::assertInstanceOf(
            StartSession::class,
            $app->service<StartSession>(),
        );
    }
}

<<__EntryPoint>>
async function laravel_session_service_provider_test(): Awaitable<void> {
    await (new SessionServiceProviderTest())->run();
}
