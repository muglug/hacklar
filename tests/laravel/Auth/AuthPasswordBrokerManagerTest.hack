namespace Hacklar\Test\Laravel\Auth;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\Passwords\{
    CacheTokenRepository,
    DatabaseTokenRepository,
    PasswordBrokerManager,
};

/**
 * Port of laravel/framework tests/Auth/AuthPasswordBrokerManagerTest.php.
 *
 * Laravel's manager reads the configuration from the container; here it
 * is constructed with the auth.passwords entries and the default name.
 * Broker names are strings, so the backed-enum cases check the same
 * caching and default-switching with string names, and Laravel's
 * passthrough double of resolve() becomes a check that the same broker is
 * returned twice.
 *
 * Added: the database and cache drivers and the undefined-broker error,
 * which Laravel covers in its integration tests.
 */
final class AuthPasswordBrokerManagerTest extends TestCase {
    public async function testBrokerCanResolveBackedEnum(): Awaitable<void> {
        $manager = await self::getManager();

        $result1 = $manager->broker('users');
        $result2 = $manager->broker();

        self::assertSame($result1, $result2);
        self::assertInstanceOf(
            DatabaseTokenRepository::class,
            $result1->getRepository(),
        );
    }

    public async function testSetDefaultDriverAcceptsBackedEnum(
    ): Awaitable<void> {
        $manager = await self::getManager();
        $manager->setDefaultDriver('cached');

        self::assertSame('cached', $manager->getDefaultDriver());
        self::assertInstanceOf(
            CacheTokenRepository::class,
            $manager->broker()->getRepository(),
        );
    }

    public async function testUndefinedBrokerThrows(): Awaitable<void> {
        $manager = await self::getManager();
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $manager->broker('missing'),
            'Password resetter [missing] is not defined.',
        );
    }

    private static async function getManager(
    ): Awaitable<PasswordBrokerManager<PasswordBrokerTestUser>> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
            ':memory:',
        );
        return new PasswordBrokerManager<PasswordBrokerTestUser>(
            dict[
                'users' => shape(
                    'provider' => 'users',
                    'table' => 'password_reset_tokens',
                    'expire' => 60,
                    'throttle' => 60,
                ),
                'cached' => shape('driver' => 'cache', 'provider' => 'users'),
            ],
            'users',
            $_ ==> new PasswordBrokerTestUsers(),
            new \Illuminate\Hashing\BcryptHasher(dict['rounds' => 4]),
            'base64:'.\base64_encode('key'),
            new PasswordBrokerManagerTestConnections($db),
            new \Illuminate\Cache\CacheManager(
                new \Illuminate\Container\Container(),
                shape(
                    'default' => 'array',
                    'stores' => dict['array' => shape('driver' => 'array')],
                ),
            ),
        );
    }
}

final class PasswordBrokerManagerTestConnections
    implements \Illuminate\Database\ConnectionResolverInterface {
    public function __construct(private \Hacklar\Executor $db) {}

    public function connection(?string $_name = null): \Hacklar\Executor {
        return $this->db;
    }

    public function getDefaultConnection(): string {
        return 'sqlite';
    }

    public function setDefaultConnection(string $_name): void {}
}

<<__EntryPoint>>
async function laravel_auth_password_broker_manager_test(): Awaitable<void> {
    await (new AuthPasswordBrokerManagerTest())->run();
}
