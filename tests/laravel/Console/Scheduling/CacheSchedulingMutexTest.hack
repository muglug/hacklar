namespace Hacklar\Test\Laravel\Console\Scheduling;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{ArrayStore, Repository};
use type Illuminate\Console\Scheduling\{
    CacheEventMutex,
    CacheSchedulingMutex,
    Event,
};

/**
 * Port of laravel/framework tests/Console/Scheduling/CacheSchedulingMutexTest.php.
 *
 * The store without locks is the session store; Laravel uses StorageStore,
 * which is not ported. The time is a fixed DateTimeImmutable where
 * Laravel's is Carbon::now(). Nothing is left out.
 */
final class CacheSchedulingMutexTest extends TestCase {
    private FakeCacheFactory $cacheFactory;
    private CacheSchedulingMutex $cacheMutex;
    private Event $event;
    private \DateTimeImmutable $time;

    public function __construct() {
        $this->cacheFactory = new FakeCacheFactory();
        $this->cacheMutex = new CacheSchedulingMutex($this->cacheFactory);
        $this->event =
            new Event(new CacheEventMutex($this->cacheFactory), 'command');
        $this->time = new \DateTimeImmutable('2024-01-08 14:25:00');
    }

    <<__Override>>
    protected function setUp(): void {
        $this->cacheFactory = new FakeCacheFactory();
        $this->cacheMutex = new CacheSchedulingMutex($this->cacheFactory);
        $this->event =
            new Event(new CacheEventMutex($this->cacheFactory), 'command');
    }

    private function mutexName(): string {
        return $this->event->mutexName().$this->time->format('Hi');
    }

    public async function testMutexReceivesCorrectCreate(): Awaitable<void> {
        $this->cacheFactory->repository = storage_repository();

        self::assertTrue(
            await $this->cacheMutex->create($this->event, $this->time),
        );
        self::assertTrue(
            await $this->cacheFactory->repository->has($this->mutexName()),
        );
    }

    public async function testCanUseCustomConnection(): Awaitable<void> {
        $this->cacheFactory->repository = storage_repository();
        $this->cacheMutex->useStore('test');

        self::assertTrue(
            await $this->cacheMutex->create($this->event, $this->time),
        );
        self::assertSame('test', $this->cacheFactory->name);
    }

    public async function testPreventsMultipleRuns(): Awaitable<void> {
        $repository = storage_repository();
        await $repository->add($this->mutexName(), true, 3600);
        $this->cacheFactory->repository = $repository;

        self::assertFalse(
            await $this->cacheMutex->create($this->event, $this->time),
        );
    }

    public async function testChecksForNonRunSchedule(): Awaitable<void> {
        $this->cacheFactory->repository = storage_repository();

        self::assertFalse(
            await $this->cacheMutex->exists($this->event, $this->time),
        );
    }

    public async function testChecksForAlreadyRunSchedule(): Awaitable<void> {
        $repository = storage_repository();
        await $repository->add($this->mutexName(), true, 3600);
        $this->cacheFactory->repository = $repository;

        self::assertTrue(
            await $this->cacheMutex->exists($this->event, $this->time),
        );
    }

    public async function testMutexReceivesCorrectCreateWithLockProvider(
    ): Awaitable<void> {
        $this->cacheFactory->repository = new Repository(new ArrayStore());

        self::assertTrue(
            await $this->cacheMutex->create($this->event, $this->time),
        );
    }

    public async function testPreventsMultipleRunsWithLockProvider(
    ): Awaitable<void> {
        $this->cacheFactory->repository = new Repository(new ArrayStore());

        // first create the lock, so we can test that the next call fails.
        await $this->cacheMutex->create($this->event, $this->time);

        self::assertFalse(
            await $this->cacheMutex->create($this->event, $this->time),
        );
    }

    public async function testChecksForNonRunScheduleWithLockProvider(
    ): Awaitable<void> {
        $this->cacheFactory->repository = new Repository(new ArrayStore());

        self::assertFalse(
            await $this->cacheMutex->exists($this->event, $this->time),
        );
    }

    public async function testChecksForAlreadyRunScheduleWithLockProvider(
    ): Awaitable<void> {
        $this->cacheFactory->repository = new Repository(new ArrayStore());

        await $this->cacheMutex->create($this->event, $this->time);

        self::assertTrue(
            await $this->cacheMutex->exists($this->event, $this->time),
        );
    }
}

<<__EntryPoint>>
async function laravel_console_scheduling_cache_scheduling_mutex_test(
): Awaitable<void> {
    await (new CacheSchedulingMutexTest())->run();
}
