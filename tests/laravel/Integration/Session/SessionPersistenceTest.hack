namespace Hacklar\Test\Laravel\Integration\Session;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type HackCompat\Session\SessionHandlerInterface;
use type Illuminate\Http\Request;
use type Illuminate\Session\{SessionManager, TokenMismatchException};
use type Illuminate\Session\Middleware\StartSession;

final class FakeNullSessionHandler implements SessionHandlerInterface {
    use \HackCompat\Session\SessionHandlerLifecycle;

    public bool $written = false;

    public async function read(string $_sessionId): Awaitable<string> {
        return '';
    }

    public async function write(
        string $_sessionId,
        string $_data,
    ): Awaitable<bool> {
        $this->written = true;
        return true;
    }

    public async function destroy(string $_sessionId): Awaitable<bool> {
        return true;
    }

    public async function gc(int $_lifetime): Awaitable<int> {
        return 0;
    }
}

/**
 * Port of laravel/framework tests/Integration/Session/SessionPersistenceTest.php.
 *
 * The 'web' group is the StartSession middleware over a SessionManager
 * whose "fake-null" driver is the recording handler, registered with
 * extend(). FakeNullSessionHandler implements the handler interface, as
 * NullSessionHandler is final. The application's exception handler
 * renders the route's TokenMismatchException.
 */
final class SessionPersistenceTest extends ApplicationTestCase {
    public async function testSessionIsPersistedEvenIfExceptionIsThrownFromRoute(
    ): Awaitable<void> {
        $handler = new FakeNullSessionHandler();
        self::assertFalse($handler->written);

        $manager = new SessionManager(
            $this->app(),
            'fake-null',
            null,
            shape('expire_on_close' => true),
        );
        $manager->extend('fake-null', $_ ==> $handler);
        $start = new StartSession($manager);
        $this->app()
            ->router()
            ->get('/', async $_ ==> {
                throw new TokenMismatchException();
            })
            ->middleware(
                vec[
                    (Request $request, \HackCompat\Handler $next) ==>
                        $start->handle($request, $next),
                ],
            );

        await $this->get('/');

        self::assertTrue($handler->written);
    }
}

<<__EntryPoint>>
async function laravel_integration_session_session_persistence_test(
): Awaitable<void> {
    await (new SessionPersistenceTest())->run();
}
