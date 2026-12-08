namespace Hacklar\Test\Laravel\Console\Scheduling;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{ArrayStore, Repository};
use type Illuminate\Console\Scheduling\{CacheEventMutex, Event};

/**
 * Port of laravel/framework tests/Console/Scheduling/CacheEventMutexTest.php.
 *
 * The store without locks is the session store; Laravel uses StorageStore,
 * which is not ported. Left out:
 * testCheckingForOverlapDoesNotAcquireLockWithLockProvider (an anonymous
 * ArrayStore subclass counting acquisitions; ArrayStore is final and Hack
 * has no anonymous classes) and
 * testOverlapsForRunningTaskWithLockThatCannotReportWhetherItIsLocked (a
 * Double of Lock; every Hack lock reports isLocked).
 */
final class CacheEventMutexTest extends TestCase {
    private FakeCacheFactory $cacheFactory;
    private CacheEventMutex $cacheMutex;
    private Event $event;

    public function __construct() {
        $this->cacheFactory = new FakeCacheFactory();
        $this->cacheMutex = new CacheEventMutex($this->cacheFactory);
        $this->event = new Event($this->cacheMutex, 'command');
    }

    <<__Override>>
    protected function setUp(): void {
        $this->cacheFactory = new FakeCacheFactory();
        $this->cacheMutex = new CacheEventMutex($this->cacheFactory);
        $this->event = new Event($this->cacheMutex, 'command');
    }

    public async function testPreventOverlap(): Awaitable<void> {
        $this->cacheFactory->repository = storage_repository();

        self::assertTrue(await $this->cacheMutex->create($this->event));
    }

    public async function testCustomConnection(): Awaitable<void> {
        $this->cacheFactory->repository = storage_repository();
        $this->cacheMutex->useStore('test');

        self::assertTrue(await $this->cacheMutex->create($this->event));
        self::assertSame('test', $this->cacheFactory->name);
    }

    public async function testPreventOverlapFails(): Awaitable<void> {
        $repository = storage_repository();
        await $repository->add($this->event->mutexName(), true, 60);
        $this->cacheFactory->repository = $repository;

        self::assertFalse(await $this->cacheMutex->create($this->event));
    }

    public async function testOverlapsForNonRunningTask(): Awaitable<void> {
        $this->cacheFactory->repository = storage_repository();

        self::assertFalse(await $this->cacheMutex->exists($this->event));
    }

    public async function testOverlapsForRunningTask(): Awaitable<void> {
        $repository = storage_repository();
        await $repository->add($this->event->mutexName(), true, 60);
        $this->cacheFactory->repository = $repository;

        self::assertTrue(await $this->cacheMutex->exists($this->event));
    }

    public async function testResetOverlap(): Awaitable<void> {
        $repository = storage_repository();
        await $repository->add($this->event->mutexName(), true, 60);
        $this->cacheFactory->repository = $repository;

        await $this->cacheMutex->forget($this->event);

        self::assertFalse(await $repository->has($this->event->mutexName()));
    }

    public async function testPreventOverlapWithLockProvider(
    ): Awaitable<void> {
        $this->cacheFactory->repository = new Repository(new ArrayStore());

        self::assertTrue(await $this->cacheMutex->create($this->event));
    }

    public async function testPreventOverlapFailsWithLockProvider(
    ): Awaitable<void> {
        $this->cacheFactory->repository = new Repository(new ArrayStore());

        // first create the lock, so we can test that the next call fails.
        await $this->cacheMutex->create($this->event);

        self::assertFalse(await $this->cacheMutex->create($this->event));
    }

    public async function testOverlapsForNonRunningTaskWithLockProvider(
    ): Awaitable<void> {
        $this->cacheFactory->repository = new Repository(new ArrayStore());

        self::assertFalse(await $this->cacheMutex->exists($this->event));
    }

    public async function testOverlapsForRunningTaskWithLockProvider(
    ): Awaitable<void> {
        $this->cacheFactory->repository = new Repository(new ArrayStore());

        await $this->cacheMutex->create($this->event);

        self::assertTrue(await $this->cacheMutex->exists($this->event));
    }

    public async function testResetOverlapWithLockProvider(): Awaitable<void> {
        $this->cacheFactory->repository = new Repository(new ArrayStore());

        await $this->cacheMutex->create($this->event);

        await $this->cacheMutex->forget($this->event);

        self::assertFalse(await $this->cacheMutex->exists($this->event));
    }
}

<<__EntryPoint>>
async function laravel_console_scheduling_cache_event_mutex_test(
): Awaitable<void> {
    await (new CacheEventMutexTest())->run();
}
