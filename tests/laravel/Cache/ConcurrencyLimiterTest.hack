namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Clock;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{ArrayStore, Lock, Repository};
use type Illuminate\Cache\Limiters\{
    ConcurrencyLimiter,
    LimiterTimeoutException,
};
use type Illuminate\Contracts\Cache\LockProvider;

/**
 * Port of laravel/framework tests/Cache/ConcurrencyLimiterTest.php.
 *
 * Carbon::setTestNow and Sleep::fake(syncWithCarbon: true) become one
 * frozen Hacklar\Clock shared by the ArrayStore and the limiter: a
 * limiter wait advances it instead of sleeping, and
 * ConcurrencyLimiterMockThatDoesntRelease counts those waits in place of
 * Sleep::assertSleptTimes. Callbacks are async, and the list they append
 * to is a Ref, since Hack lambdas capture by value. The backed enum is a
 * Hack enum declared `as string`.
 *
 * Left out:
 * - testFunnelMethodAcceptsUnitEnum: Hack has no unit enums.
 */
final class ConcurrencyLimiterTest extends TestCase {
    private Repository $repository;
    private Clock $clock;

    public function __construct() {
        $this->clock = new Clock('UTC', \time());
        $this->repository = new Repository(new ArrayStore());
    }

    <<__Override>>
    protected function setUp(): void {
        $this->clock = new Clock('UTC', \time());
        $this->repository = new Repository(
            new ArrayStore(false, $this->clock),
            shape(),
            $this->clock,
        );
    }

    public async function testItLocksTasksWhenNoSlotAvailable(
    ): Awaitable<void> {
        $store = new \HH\Lib\Ref(vec[]);

        foreach (vec[1, 2] as $i) {
            await $this->doesntRelease('key', 2, 5)
                ->block(2, async () ==> {
                    $store->value[] = $i;
                });
        }

        try {
            await $this->doesntRelease('key', 2, 5)
                ->block(0, async () ==> {
                    $store->value[] = 3;
                });
        } catch (\Throwable $e) {
            self::assertInstanceOf(LimiterTimeoutException::class, $e);
        }

        await $this->doesntRelease('other_key', 2, 5)
            ->block(2, async () ==> {
                $store->value[] = 4;
            });

        self::assertEquals(vec[1, 2, 4], $store->value);
    }

    public async function testItReleasesLockAfterTaskFinishes(
    ): Awaitable<void> {
        $store = new \HH\Lib\Ref(vec[]);

        foreach (vec[1, 2, 3, 4] as $i) {
            await (
                new ConcurrencyLimiter(
                    $this->locks(),
                    'key',
                    2,
                    5,
                    $this->clock,
                )
            )->block(2, async () ==> {
                $store->value[] = $i;
            });
        }

        self::assertEquals(vec[1, 2, 3, 4], $store->value);
    }

    public async function testItReleasesLockIfTaskTookTooLong(
    ): Awaitable<void> {
        $store = new \HH\Lib\Ref(vec[]);

        $lock = $this->doesntRelease('key', 1, 1);

        await $lock->block(2, async () ==> {
            $store->value[] = 1;
        });

        try {
            await $lock->block(0, async () ==> {
                $store->value[] = 2;
            });
        } catch (\Throwable $e) {
            self::assertInstanceOf(LimiterTimeoutException::class, $e);
        }

        $this->clock->advanceMicroseconds(1200000);

        await $lock->block(0, async () ==> {
            $store->value[] = 3;
        });

        self::assertEquals(vec[1, 3], $store->value);
    }

    public async function testItFailsImmediatelyOrRetriesForAWhileBasedOnAGivenTimeout(
    ): Awaitable<void> {
        $store = new \HH\Lib\Ref(vec[]);

        $lock = $this->doesntRelease('key', 1, 2);

        await $lock->block(2, async () ==> {
            $store->value[] = 1;
        });

        try {
            await $lock->block(0, async () ==> {
                $store->value[] = 2;
            });
        } catch (\Throwable $e) {
            self::assertInstanceOf(LimiterTimeoutException::class, $e);
        }

        await $lock->block(3, async () ==> {
            $store->value[] = 3;
        });

        self::assertEquals(vec[1, 3], $store->value);
    }

    public async function testItFailsAfterRetryTimeout(): Awaitable<void> {
        $store = new \HH\Lib\Ref(vec[]);

        $lock = $this->doesntRelease('key', 1, 10);

        await $lock->block(2, async () ==> {
            $store->value[] = 1;
        });

        try {
            await $lock->block(2, async () ==> {
                $store->value[] = 2;
            });
        } catch (\Throwable $e) {
            self::assertInstanceOf(LimiterTimeoutException::class, $e);
        }

        self::assertEquals(vec[1], $store->value);
    }

    public async function testRetryTimeoutRespectsFakedSleep(
    ): Awaitable<void> {
        $lock = $this->doesntRelease('key', 1, 10);

        await $lock->block(2, async () ==> null);

        try {
            await $lock->block(2, async () ==> null, 500);
            self::fail('Expected LimiterTimeoutException.');
        } catch (LimiterTimeoutException $_) {
            // 2s timeout / 500ms faked sleeps advancing the clock
            self::assertSame(4, $lock->sleeps);
        }
    }

    public async function testItReleasesIfErrorIsThrown(): Awaitable<void> {
        $store = new \HH\Lib\Ref(vec[]);

        $lock =
            new ConcurrencyLimiter($this->locks(), 'key', 1, 5, $this->clock);

        try {
            await $lock->block(1, async () ==> {
                throw new \Error();
            });
        } catch (\Error $_) {
        }

        $lock =
            new ConcurrencyLimiter($this->locks(), 'key', 1, 5, $this->clock);
        await $lock->block(1, async () ==> {
            $store->value[] = 1;
        });

        self::assertEquals(vec[1], $store->value);
    }

    public async function testFunnelMethodOnRepository(): Awaitable<void> {
        $store = new \HH\Lib\Ref(vec[]);

        $result = await $this->repository
            ->funnel('test-funnel')
            ->limit(2)
            ->releaseAfter(5)
            ->block(2)
            ->then(async () ==> {
                $store->value[] = 1;

                return 'ok';
            });

        self::assertEquals(vec[1], $store->value);
        self::assertSame('ok', $result);
    }

    public async function testFunnelMethodAcceptsBackedEnum(): Awaitable<void> {
        $store = new \HH\Lib\Ref(vec[]);

        $result = await $this->repository
            ->funnel(ConcurrencyLimiterBackedEnum::TestFunnel)
            ->limit(2)
            ->releaseAfter(5)
            ->block(2)
            ->then(async () ==> {
                $store->value[] = 1;

                return 'ok';
            });

        self::assertEquals(vec[1], $store->value);
        self::assertSame('ok', $result);
    }

    public async function testFunnelBackedEnumSharesKeyWithStringEquivalent(
    ): Awaitable<void> {
        // Fill all slots using the backed enum's string value
        foreach (vec[1, 2] as $_i) {
            await $this->doesntRelease('test-funnel', 2, 5)
                ->block(2, async () ==> null);
        }

        // Try to acquire via the BackedEnum — should conflict with the string key
        $result = await $this->repository
            ->funnel(ConcurrencyLimiterBackedEnum::TestFunnel)
            ->limit(2)
            ->releaseAfter(5)
            ->block(0)
            ->then(async () ==> 'success', async ($_e) ==> 'failed');

        self::assertSame('failed', $result);
    }

    public function testFunnelThrowsExceptionWhenStoreDoesNotSupportLocks(
    ): void {
        $store = new CacheRepositoryTestStore();
        $repository = new Repository($store);

        self::assertThrows(
            \BadMethodCallException::class,
            () ==> $repository->funnel('test'),
            'This cache store does not support locks.',
        );
    }

    public async function testFunnelWithFailureCallback(): Awaitable<void> {
        $store = new \HH\Lib\Ref(vec<arraykey>[]);

        // Fill all slots without releasing
        foreach (vec[1, 2] as $i) {
            await $this->doesntRelease('funnel-key', 2, 5)
                ->block(2, async () ==> {
                    $store->value[] = $i;
                });
        }

        // Try to acquire when all slots are full
        $result = await $this->repository
            ->funnel('funnel-key')
            ->limit(2)
            ->releaseAfter(5)
            ->block(0)
            ->then(
                async () ==> {
                    $store->value[] = 'success';
                    return null;
                },
                async ($e) ==> {
                    self::assertInstanceOf(LimiterTimeoutException::class, $e);
                    $store->value[] = 'failed';

                    return 'failure-result';
                },
            );

        self::assertEquals(vec[1, 2, 'failed'], $store->value);
        self::assertSame('failure-result', $result);
    }

    private function locks(): LockProvider {
        return $this->repository->getStore() as LockProvider;
    }

    private function doesntRelease(
        string $name,
        int $maxLocks,
        int $releaseAfter,
    ): ConcurrencyLimiterMockThatDoesntRelease {
        return new ConcurrencyLimiterMockThatDoesntRelease(
            $this->locks(),
            $name,
            $maxLocks,
            $releaseAfter,
            $this->clock,
        );
    }
}

// A limiter that never frees its slots and counts its waits.
final class ConcurrencyLimiterMockThatDoesntRelease extends ConcurrencyLimiter {
    public int $sleeps = 0;

    <<__Override>>
    protected async function release(Lock $_lock): Awaitable<void> {}

    <<__Override>>
    protected async function sleep(int $milliseconds): Awaitable<void> {
        $this->sleeps++;
        await parent::sleep($milliseconds);
    }
}

enum ConcurrencyLimiterBackedEnum: string as string {
    TestFunnel = 'test-funnel';
}

<<__EntryPoint>>
async function laravel_cache_concurrency_limiter_test(): Awaitable<void> {
    await (new ConcurrencyLimiterTest())->run();
}
