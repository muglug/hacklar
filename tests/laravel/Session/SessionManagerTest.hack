namespace Hacklar\Test\Laravel\Session;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Session\SessionManager;

/**
 * Port of laravel/framework tests/Session/SessionManagerTest.php.
 *
 * The manager holds its default driver and takes a typed config shape in
 * place of the config repository, so the test reads the driver back from
 * the manager. A Hack enum declared `as string` passes as its value where
 * Laravel takes a BackedEnum.
 *
 * Left out:
 * - testRedisDriverUsesConfiguredSessionPrefix and
 *   testRedisDriverFallsBackToCachePrefixWhenNoSessionPrefix: there is no
 *   redis cache store, so the redis driver's handler takes a Redis
 *   connection (whose own prefix applies) instead of a cache repository
 *   with a session prefix, and upstream's Redis factory is a mock.
 */
final class SessionManagerTest extends TestCase {
    public function testSetDefaultDriverAcceptsBackedEnum(): void {
        $manager = new SessionManager(new Container(), 'file');
        $manager->setDefaultDriver(SessionDriverName::Array);

        self::assertSame('array', $manager->getDefaultDriver());
    }
}

enum SessionDriverName: string as string {
    Array = 'array';
}

<<__EntryPoint>>
async function laravel_session_session_manager_test(): Awaitable<void> {
    await (new SessionManagerTest())->run();
}
