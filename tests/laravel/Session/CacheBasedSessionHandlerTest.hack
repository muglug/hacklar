namespace Hacklar\Test\Laravel\Session;

use type Hacklar\Clock;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{ArrayStore, Repository};
use type Illuminate\Session\CacheBasedSessionHandler;

/**
 * Port of laravel/framework tests/Session/CacheBasedSessionHandlerTest.php.
 *
 * Laravel's test uses an ArrayStore repository, as this port does.
 * Carbon::setTestNow becomes a frozen Hacklar\Clock shared by the cache.
 * The handler's validateId, read, write, destroy and gc are async because
 * the cache is.
 */
final class CacheBasedSessionHandlerTest extends TestCase {
    private ?Repository $cache = null;

    private function sessionHandler(
        ?Clock $clock = null,
    ): CacheBasedSessionHandler {
        $this->cache = new Repository(new ArrayStore(false, $clock));
        return new CacheBasedSessionHandler($this->cache, 10);
    }

    public function test_open(): void {
        $result = ($this->sessionHandler())->open('path', 'session_name');
        self::assertTrue($result);
    }

    public function test_close(): void {
        $result = ($this->sessionHandler())->close();
        self::assertTrue($result);
    }

    public function test_it_creates_session_ids(): void {
        $sessionId = ($this->sessionHandler())->create_sid();

        self::assertNotEmpty($sessionId);
    }

    public async function test_validate_id_checks_cache(): Awaitable<void> {
        $sessionHandler = $this->sessionHandler();
        self::assertFalse(await $sessionHandler->validateId('session_id'));

        await $sessionHandler->write('session_id', 'session_data');

        self::assertTrue(await $sessionHandler->validateId('session_id'));
    }

    public async function test_read_returns_data_from_cache(): Awaitable<void> {
        $sessionHandler = $this->sessionHandler();
        await $sessionHandler->write('session_id', 'session_data');

        $data = await $sessionHandler->read('session_id');
        self::assertSame('session_data', $data);
    }

    public async function test_read_returns_empty_string_if_no_data(
    ): Awaitable<void> {
        $data = await ($this->sessionHandler())->read('some_id');
        self::assertSame('', $data);
    }

    public async function test_write_stores_data_in_cache(): Awaitable<void> {
        // 2000-01-01 00:00:00 UTC.
        $clock = new Clock('UTC', 946684800);
        $sessionHandler = $this->sessionHandler($clock);

        $result = await $sessionHandler->write('session_id', 'session_data');
        self::assertTrue($result);

        // 10 minutes (600 seconds) later, still within the TTL.
        $clock->advance(599);
        self::assertSame(
            'session_data',
            await $sessionHandler->read('session_id'),
        );

        // just past the 10 minute TTL, the entry should have expired.
        $clock->advance(2);
        self::assertSame('', await $sessionHandler->read('session_id'));
    }

    public async function test_destroy_removes_data_from_cache(
    ): Awaitable<void> {
        $sessionHandler = $this->sessionHandler();
        await $sessionHandler->write('session_id', 'session_data');

        $result = await $sessionHandler->destroy('session_id');

        self::assertTrue($result);
        self::assertSame('', await $sessionHandler->read('session_id'));
    }

    public async function test_gc_returns_zero(): Awaitable<void> {
        $result = await ($this->sessionHandler())->gc(120);

        self::assertEquals(0, $result);
    }

    public function test_get_cache_returns_cache_instance(): void {
        $sessionHandler = $this->sessionHandler();
        $cacheInstance = $sessionHandler->getCache();

        self::assertSame($this->cache, $cacheInstance);
    }
}

<<__EntryPoint>>
async function laravel_session_cache_based_session_handler_test(
): Awaitable<void> {
    await (new CacheBasedSessionHandlerTest())->run();
}
