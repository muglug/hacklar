namespace Hacklar\Test\Laravel\Session;

use type HackCompat\Session\SessionHandlerInterface;
use type Hacklar\Clock;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Session\ArraySessionHandler;

/**
 * Port of laravel/framework tests/Session/ArraySessionHandlerTest.php.
 *
 * The handler's read, write, destroy and gc are async, and
 * Carbon::setTestNow becomes a frozen Hacklar\Clock given to the handler.
 * The handler implements HackCompat's async SessionHandlerInterface in
 * place of PHP's.
 */
final class ArraySessionHandlerTest extends TestCase {
    public function test_it_implements_the_session_handler_interface(): void {
        self::assertInstanceOf(
            SessionHandlerInterface::class,
            new ArraySessionHandler(10),
        );
    }

    public function test_it_creates_session_ids(): void {
        $sessionId = (new ArraySessionHandler(10))->create_sid();

        self::assertNotEmpty($sessionId);
    }

    public function test_it_initializes_the_session(): void {
        $handler = new ArraySessionHandler(10);

        self::assertTrue($handler->open('', ''));
    }

    public async function test_it_validates_session_ids(): Awaitable<void> {
        $handler = new ArraySessionHandler(10);

        self::assertFalse($handler->validateId('foo'));

        await $handler->write('foo', 'bar');

        self::assertTrue($handler->validateId('foo'));
    }

    public function test_it_closes_the_session(): void {
        $handler = new ArraySessionHandler(10);

        self::assertTrue($handler->close());
    }

    public async function test_it_reads_data_from_the_session(
    ): Awaitable<void> {
        $handler = new ArraySessionHandler(10);

        await $handler->write('foo', 'bar');

        self::assertSame('bar', await $handler->read('foo'));
    }

    public async function test_it_reads_data_from_an_almost_expired_session(
    ): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $handler = new ArraySessionHandler(10, $clock);

        await $handler->write('foo', 'bar');

        $clock->advance(10 * 60);
        self::assertSame('bar', await $handler->read('foo'));
    }

    public async function test_it_reads_data_from_an_expired_session(
    ): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $handler = new ArraySessionHandler(10, $clock);

        await $handler->write('foo', 'bar');

        $clock->advance(10 * 60 + 1);
        self::assertSame('', await $handler->read('foo'));
    }

    public async function test_it_reads_data_from_a_non_existing_session(
    ): Awaitable<void> {
        $handler = new ArraySessionHandler(10);

        self::assertSame('', await $handler->read('foo'));
    }

    public async function test_it_writes_session_data(): Awaitable<void> {
        $handler = new ArraySessionHandler(10);

        self::assertTrue(await $handler->write('foo', 'bar'));
        self::assertSame('bar', await $handler->read('foo'));

        self::assertTrue(await $handler->write('foo', 'baz'));
        self::assertSame('baz', await $handler->read('foo'));
    }

    public async function test_it_destroys_a_session(): Awaitable<void> {
        $handler = new ArraySessionHandler(10);

        self::assertTrue(await $handler->destroy('foo'));

        await $handler->write('foo', 'bar');

        self::assertTrue(await $handler->destroy('foo'));
        self::assertSame('', await $handler->read('foo'));
    }

    public async function test_it_cleans_up_old_sessions(): Awaitable<void> {
        $clock = new Clock('UTC', \time());
        $handler = new ArraySessionHandler(10, $clock);

        self::assertSame(0, await $handler->gc(300));

        await $handler->write('foo', 'bar');
        self::assertSame(0, await $handler->gc(300));
        self::assertSame('bar', await $handler->read('foo'));

        $clock->advance(1);

        await $handler->write('baz', 'qux');

        // Carbon is mutable, so upstream's clock is now 5 minutes and 1 second on.
        $clock->advance(5 * 60);

        self::assertSame(1, await $handler->gc(300));
        self::assertSame('', await $handler->read('foo'));
        self::assertSame('qux', await $handler->read('baz'));
    }
}

<<__EntryPoint>>
async function laravel_session_array_session_handler_test(): Awaitable<void> {
    await (new ArraySessionHandlerTest())->run();
}
