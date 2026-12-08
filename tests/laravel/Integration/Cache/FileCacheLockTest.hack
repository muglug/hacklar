namespace Hacklar\Test\Laravel\Integration\Cache;

use type Hacklar\Clock;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{FileStore, Repository};
use type Illuminate\Contracts\Cache\LockTimeoutException;
use type Illuminate\Filesystem\Filesystem;

/**
 * Port of laravel/framework tests/Integration/Cache/FileCacheLockTest.php.
 *
 * The 'file' default store is a Repository over a FileStore in a temporary
 * directory, sharing a Hacklar\Clock with its locks; Sleep::fake with
 * syncWithCarbon becomes advancing that clock. Hack's Lock::get() and
 * block() require a callback, so the callback-less get() is acquire() and
 * block() without a callback runs one returning true.
 * testExceptionIfBlockCanNotAcquireLock blocks for one second rather than
 * five, since block() waits in real time.
 */
final class FileCacheLockTest extends TestCase {
    private Clock $clock;
    private Repository $cache;

    public function __construct() {
        $this->clock = new Clock();
        $this->cache = $this->makeCache();
    }

    private function makeCache(): Repository {
        return new Repository(
            new FileStore(
                new Filesystem(),
                \sys_get_temp_dir().'/laravel-file-cache-lock-'.\getmypid(),
                null,
                $this->clock,
            ),
            shape('store' => 'file'),
            $this->clock,
        );
    }

    <<__Override>>
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        $this->clock = new Clock();
        $this->clock->setTestNow(new \DateTimeImmutable());
        $this->cache = $this->makeCache();
        // flush lock from previous tests
        await $this->cache->lock('foo')->forceRelease();
        try {
            await parent::runTest($test);
        } finally {
            try {
                await $this->cache->lock('foo')->forceRelease();
            } catch (\Throwable $_) {
            }
        }
    }

    public async function testLocksCanBeAcquiredAndReleased(): Awaitable<void> {
        $lock = $this->cache->lock('foo', 10);
        self::assertTrue(await $lock->acquire());
        self::assertFalse(await $this->cache->lock('foo', 10)->acquire());
        await $lock->release();

        $lock = $this->cache->lock('foo', 10);
        self::assertTrue(await $lock->acquire());
        self::assertFalse(await $this->cache->lock('foo', 10)->acquire());
        await $this->cache->lock('foo')->release();
    }

    public async function testLocksCanBlockForSeconds(): Awaitable<void> {
        self::assertSame(
            'taylor',
            await $this->cache
                ->lock('foo', 10)
                ->block(1, async () ==> 'taylor'),
        );

        await $this->cache->lock('foo')->forceRelease();
        self::assertTrue(
            await $this->cache->lock('foo', 10)->block(1, async () ==> true),
        );
    }

    public async function testConcurrentLocksAreReleasedSafely(
    ): Awaitable<void> {
        $firstLock = $this->cache->lock('foo', 1);
        self::assertTrue(await $firstLock->acquire());
        $this->clock->advance(2);

        $secondLock = $this->cache->lock('foo', 10);
        self::assertTrue(await $secondLock->acquire());

        await $firstLock->release();

        self::assertFalse(await $this->cache->lock('foo')->acquire());
    }

    public async function testLocksWithFailedBlockCallbackAreReleased(
    ): Awaitable<void> {
        $firstLock = $this->cache->lock('foo', 10);

        try {
            await $firstLock->block(1, async (): Awaitable<void> ==> {
                throw new \Exception('failed');
            });
        } catch (\Exception $_) {
            // The lock is released however the callback failed.
        }

        $secondLock = $this->cache->lock('foo', 1);

        self::assertTrue(await $secondLock->acquire());
    }

    public async function testLocksCanBeReleasedUsingOwnerToken(
    ): Awaitable<void> {
        $firstLock = $this->cache->lock('foo', 10);
        self::assertTrue(await $firstLock->acquire());
        $owner = $firstLock->owner();

        $secondLock = $this->cache->restoreLock('foo', $owner);
        await $secondLock->release();

        self::assertTrue(await $this->cache->lock('foo')->acquire());
    }

    public async function testOwnerStatusCanBeCheckedAfterRestoringLock(
    ): Awaitable<void> {
        $firstLock = $this->cache->lock('foo', 10);
        self::assertTrue(await $firstLock->acquire());
        $owner = $firstLock->owner();

        $secondLock = $this->cache->restoreLock('foo', $owner);
        self::assertTrue(await $secondLock->isOwnedByCurrentProcess());
    }

    public async function testCacheRememberReturnsValueWhenLockWithSameKeyExists(
    ): Awaitable<void> {
        $lock = $this->cache->lock('my-key', 5);
        self::assertTrue(await $lock->acquire());

        $value = await $this->cache
            ->remember('my-key', 60, async () ==> 'expected-value');

        self::assertSame('expected-value', $value);

        await $lock->release();
    }

    public async function testIsLocked(): Awaitable<void> {
        $lock = $this->cache->lock('foo', 10);
        self::assertFalse(await $lock->isLocked());

        await $lock->acquire();
        self::assertTrue(await $lock->isLocked());

        await $lock->release();
        self::assertFalse(await $lock->isLocked());
    }

    public async function testOtherOwnerDoesNotOwnLockAfterRestore(
    ): Awaitable<void> {
        $firstLock = $this->cache->lock('foo', 10);
        self::assertTrue(await $firstLock->isOwnedBy(null));
        self::assertTrue(await $firstLock->acquire());
        self::assertTrue(await $firstLock->isOwnedBy($firstLock->owner()));

        $secondLock = $this->cache->restoreLock('foo', 'other_owner');
        self::assertTrue(await $secondLock->isOwnedBy($firstLock->owner()));
        self::assertFalse(await $secondLock->isOwnedByCurrentProcess());
    }

    public async function testExceptionIfBlockCanNotAcquireLock(
    ): Awaitable<void> {
        // acquire and not release lock
        await $this->cache->lock('foo', 10)->acquire();

        // try to get lock and hit block timeout
        await self::assertThrowsAsync(
            LockTimeoutException::class,
            () ==> $this->cache->lock('foo', 10)->block(1, async () ==> true),
        );
    }

    public async function testLockCanBeRefreshed(): Awaitable<void> {
        $lock = $this->cache->lock('foo', 10);
        self::assertTrue(await $lock->acquire());

        self::assertTrue(await $lock->refresh(20));

        self::assertFalse(await $this->cache->lock('foo', 10)->acquire());

        await $lock->release();
    }

    public async function testLockCannotBeRefreshedByAnotherOwner(
    ): Awaitable<void> {
        $firstLock = $this->cache->lock('foo', 10);
        self::assertTrue(await $firstLock->acquire());

        $secondLock = $this->cache->restoreLock('foo', 'other_owner');

        self::assertFalse(await $secondLock->refresh(20));
        self::assertTrue(await $firstLock->refresh(20));

        await $firstLock->release();
    }

    public async function testLockRefreshWithDefaultSeconds(): Awaitable<void> {
        $lock = $this->cache->lock('foo', 10);
        self::assertTrue(await $lock->acquire());

        self::assertTrue(await $lock->refresh());

        self::assertFalse(await $this->cache->lock('foo', 10)->acquire());

        await $lock->release();
    }
}

<<__EntryPoint>>
async function laravel_integration_cache_file_cache_lock_test(
): Awaitable<void> {
    await (new FileCacheLockTest())->run();
}
