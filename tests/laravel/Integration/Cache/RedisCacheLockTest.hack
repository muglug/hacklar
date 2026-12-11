namespace Hacklar\Test\Laravel\Integration\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{RedisStore, Repository};
use type Illuminate\Redis\RedisManager;

/**
 * Port of laravel/framework tests/Integration/Cache/RedisCacheLockTest.php.
 *
 * Cache::store('redis') is a Repository over a RedisStore on the configured
 * Redis server, under a random prefix so runs do not share locks. Run with
 * TEST_LARAVEL_REDIS=1 (make test-redis); otherwise the cases are skipped.
 * Hack's Lock::get() and block() require a callback, so the callback-less
 * get() is acquire() and block() without a callback runs one returning
 * true. The cache.stores.redis.lock_connection setting is the store's
 * setLockConnection().
 */
final class RedisCacheLockTest extends TestCase {
    private ?Repository $repository = null;

    <<__Override>>
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        if (\App\setting('TEST_LARAVEL_REDIS', '') !== '1') return;
        $this->repository = null;
        await parent::runTest($test);
    }

    private function store(): RedisStore {
        return $this->cache()->getStore() as RedisStore;
    }

    private function cache(): Repository {
        $this->repository ??= new Repository(new RedisStore(
            new RedisManager(\App\redis()),
            'cache-lock-test-'.\bin2hex(\random_bytes(8)).':',
        ));
        return $this->repository;
    }

    public async function testRedisLocksCanBeAcquiredAndReleased(
    ): Awaitable<void> {
        await $this->store()->lock('foo')->forceRelease();

        $lock = $this->store()->lock('foo', 10);
        self::assertTrue(await $lock->acquire());
        self::assertFalse(await $this->store()->lock('foo', 10)->acquire());
        await $lock->release();

        $lock = $this->store()->lock('foo', 10);
        self::assertTrue(await $lock->acquire());
        self::assertFalse(await $this->store()->lock('foo', 10)->acquire());
        await $this->store()->lock('foo')->release();
    }

    public function testRedisLockCanHaveASeparateConnection(): void {
        $this->store()->setLockConnection('default');

        self::assertSame(
            'default',
            $this->store()->lock('foo')->getConnectionName(),
        );
    }

    public async function testRedisLocksCanBlockForSeconds(): Awaitable<void> {
        await $this->store()->lock('foo')->forceRelease();
        self::assertSame(
            'taylor',
            await $this->store()
                ->lock('foo', 10)
                ->block(1, async () ==> {
                    return 'taylor';
                }),
        );

        await $this->store()->lock('foo')->forceRelease();
        self::assertTrue(
            await $this->store()->lock('foo', 10)->block(1, async () ==> true),
        );
    }

    public async function testConcurrentRedisLocksAreReleasedSafely(
    ): Awaitable<void> {
        await $this->store()->lock('foo')->forceRelease();

        $firstLock = $this->store()->lock('foo', 1);
        self::assertTrue(await $firstLock->acquire());
        await \HH\Asio\usleep(2000000);

        $secondLock = $this->store()->lock('foo', 10);
        self::assertTrue(await $secondLock->acquire());

        await $firstLock->release();

        self::assertFalse(await $this->store()->lock('foo')->acquire());
    }

    public async function testRedisLocksWithFailedBlockCallbackAreReleased(
    ): Awaitable<void> {
        await $this->store()->lock('foo')->forceRelease();

        $firstLock = $this->store()->lock('foo', 10);

        try {
            await $firstLock->block(1, async () ==> {
                throw new \Exception('failed');
            });
        } catch (\Exception $_) {
        }

        $secondLock = $this->store()->lock('foo', 1);

        self::assertTrue(await $secondLock->acquire());
    }

    public async function testRedisLocksCanBeReleasedUsingOwnerToken(
    ): Awaitable<void> {
        await $this->store()->lock('foo')->forceRelease();

        $firstLock = $this->store()->lock('foo', 10);
        self::assertTrue(await $firstLock->acquire());
        $owner = $firstLock->owner();

        $secondLock = $this->store()->restoreLock('foo', $owner);
        await $secondLock->release();

        self::assertTrue(await $this->store()->lock('foo')->acquire());
    }

    public async function testOwnerStatusCanBeCheckedAfterRestoringLock(
    ): Awaitable<void> {
        await $this->store()->lock('foo')->forceRelease();

        $firstLock = $this->store()->lock('foo', 10);
        self::assertTrue(await $firstLock->acquire());
        $owner = $firstLock->owner();

        $secondLock = $this->store()->restoreLock('foo', $owner);
        self::assertTrue(await $secondLock->isOwnedByCurrentProcess());
    }

    public async function testIsLocked(): Awaitable<void> {
        await $this->store()->lock('foo')->forceRelease();

        $lock = $this->store()->lock('foo', 10);
        self::assertFalse(await $lock->isLocked());

        await $lock->acquire();
        self::assertTrue(await $lock->isLocked());

        await $lock->release();
        self::assertFalse(await $lock->isLocked());
    }

    public async function testOtherOwnerDoesNotOwnLockAfterRestore(
    ): Awaitable<void> {
        await $this->store()->lock('foo')->forceRelease();

        $firstLock = $this->store()->lock('foo', 10);
        self::assertTrue(await $firstLock->isOwnedBy(null));
        self::assertTrue(await $firstLock->acquire());
        self::assertTrue(await $firstLock->isOwnedBy($firstLock->owner()));

        $secondLock = $this->store()->restoreLock('foo', 'other_owner');
        self::assertTrue(await $secondLock->isOwnedBy($firstLock->owner()));
        self::assertFalse(await $secondLock->isOwnedByCurrentProcess());
    }

    public async function testRedisLockCanBeRefreshed(): Awaitable<void> {
        await $this->store()->lock('foo')->forceRelease();

        $lock = $this->store()->lock('foo', 10);
        self::assertTrue(await $lock->acquire());

        self::assertTrue(await $lock->refresh(20));

        self::assertFalse(await $this->store()->lock('foo', 10)->acquire());

        await $lock->release();
    }

    public async function testRedisLockCannotBeRefreshedByAnotherOwner(
    ): Awaitable<void> {
        await $this->store()->lock('foo')->forceRelease();

        $firstLock = $this->store()->lock('foo', 10);
        self::assertTrue(await $firstLock->acquire());

        $secondLock = $this->store()->restoreLock('foo', 'other_owner');

        self::assertFalse(await $secondLock->refresh(20));

        self::assertTrue(await $firstLock->refresh(20));

        await $firstLock->release();
    }

    public async function testRedisLockRefreshWithDefaultSeconds(
    ): Awaitable<void> {
        await $this->store()->lock('foo')->forceRelease();

        $lock = $this->store()->lock('foo', 10);
        self::assertTrue(await $lock->acquire());

        self::assertTrue(await $lock->refresh());
        self::assertFalse(await $this->store()->lock('foo', 10)->acquire());

        await $lock->release();
    }

    public async function testRedisLockRefreshWithNoExpirationDoesNotReleaseLock(
    ): Awaitable<void> {
        await $this->store()->lock('foo')->forceRelease();

        $lock = $this->store()->lock('foo');
        self::assertTrue(await $lock->acquire());
        self::assertTrue(await $lock->refresh());
        self::assertFalse(await $this->store()->lock('foo')->acquire());

        await $lock->release();
    }

    public async function testRedisLockRefreshWithZeroSecondsRemovesExpirationWithoutReleasingLock(
    ): Awaitable<void> {
        await $this->store()->lock('foo')->forceRelease();

        $lock = $this->store()->lock('foo', 10);
        self::assertTrue(await $lock->acquire());
        self::assertTrue(await $lock->refresh(0));
        self::assertFalse(await $this->store()->lock('foo')->acquire());

        await $lock->release();
    }
}

<<__EntryPoint>>
async function laravel_integration_cache_redis_cache_lock_test(
): Awaitable<void> {
    await (new RedisCacheLockTest())->run();
}
