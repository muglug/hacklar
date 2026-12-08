namespace Hacklar\Test\Laravel\Redis;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Redis\LimiterTimeoutException;
use type Illuminate\Redis\Connections\Connection;
use type Illuminate\Redis\Limiters\ConcurrencyLimiter;

/**
 * Port of laravel/framework tests/Redis/ConcurrentLimiterTest.php and the
 * key-shape cases of tests/Redis/ConcurrencyLimiterTest.php.
 *
 * The cases run against the configured server when TEST_LARAVEL_REDIS=1
 * (make test-redis sets it); each uses a random key name instead of
 * flushing the database. Callbacks are async and append to a vec on the
 * test. ConcurrencyLimiterTest's doubles of the phpredis and Predis
 * cluster clients are covered by testHashTagsWrapClusterKeys, which checks
 * Connection::hasHashTag, the rule getPrefix() applies on a cluster.
 */
final class ConcurrentLimiterTest extends TestCase {
    private vec<int> $store = vec[];

    <<__Override>>
    protected function setUp(): void {
        $this->store = vec[];
    }

    private function push(int $value): (function(): Awaitable<void>) {
        return async () ==> {
            $this->store[] = $value;
        };
    }

    public async function testItLocksTasksWhenNoSlotAvailable(
    ): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $key = self::key();
        foreach (vec[1, 2] as $i) {
            await (
                new ConcurrencyLimiterMockThatDoesntRelease($redis, $key, 2, 5)
            )
                ->block(2, $this->push($i));
        }
        try {
            await (
                new ConcurrencyLimiterMockThatDoesntRelease($redis, $key, 2, 5)
            )
                ->block(0, $this->push(3));
        } catch (\Throwable $e) {
            self::assertTrue($e is LimiterTimeoutException);
        }
        await (
            new ConcurrencyLimiterMockThatDoesntRelease(
                $redis,
                self::key(),
                2,
                5,
            )
        )->block(2, $this->push(4));
        self::assertEquals(vec[1, 2, 4], $this->store);
    }

    public async function testItReleasesLockAfterTaskFinishes(
    ): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $key = self::key();
        foreach (vec[1, 2, 3, 4] as $i) {
            await (new ConcurrencyLimiter($redis, $key, 2, 5))
                ->block(2, $this->push($i));
        }
        self::assertEquals(vec[1, 2, 3, 4], $this->store);
    }

    public async function testItReleasesLockIfTaskTookTooLong(
    ): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $lock = new ConcurrencyLimiterMockThatDoesntRelease(
            $redis,
            self::key(),
            1,
            1,
        );
        await $lock->block(2, $this->push(1));
        try {
            await $lock->block(0, $this->push(2));
        } catch (\Throwable $e) {
            self::assertTrue($e is LimiterTimeoutException);
        }
        await \HH\Asio\usleep(1200000);
        await $lock->block(0, $this->push(3));
        self::assertEquals(vec[1, 3], $this->store);
    }

    public async function testItFailsImmediatelyOrRetriesForAWhileBasedOnAGivenTimeout(
    ): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $lock = new ConcurrencyLimiterMockThatDoesntRelease(
            $redis,
            self::key(),
            1,
            2,
        );
        await $lock->block(2, $this->push(1));
        try {
            await $lock->block(0, $this->push(2));
        } catch (\Throwable $e) {
            self::assertTrue($e is LimiterTimeoutException);
        }
        await $lock->block(3, $this->push(3));
        self::assertEquals(vec[1, 3], $this->store);
    }

    public async function testItFailsAfterRetryTimeout(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $lock = new ConcurrencyLimiterMockThatDoesntRelease(
            $redis,
            self::key(),
            1,
            10,
        );
        await $lock->block(2, $this->push(1));
        try {
            await $lock->block(2, $this->push(2));
        } catch (\Throwable $e) {
            self::assertTrue($e is LimiterTimeoutException);
        }
        self::assertEquals(vec[1], $this->store);
    }

    public async function testItReleasesIfErrorIsThrown(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $key = self::key();
        try {
            await (new ConcurrencyLimiter($redis, $key, 1, 5))->block(
                1,
                async () ==> {
                    throw new \Error();
                },
            );
        } catch (\Error $_) {
        }
        await (new ConcurrencyLimiter($redis, $key, 1, 5))
            ->block(1, $this->push(1));
        self::assertEquals(vec[1], $this->store);
    }

    public async function testFunnelBuilderRunsTheCallback(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $result = await $redis->funnel(self::key())
            ->limit(1)
            ->releaseAfter(5)
            ->block(1)
            ->then(async () ==> 'ran');
        self::assertSame('ran', $result);
    }

    public function testHashTagsWrapClusterKeys(): void {
        self::assertFalse(Connection::hasHashTag('key'));
        self::assertTrue(Connection::hasHashTag('{user}:key'));
        self::assertFalse(Connection::hasHashTag('{key'));
        self::assertFalse(Connection::hasHashTag('{}key'));
    }

    private static function key(): string {
        return 'limiter-test-'.\bin2hex(\random_bytes(8));
    }

    private function redis(): ?Connection {
        if (\App\setting('TEST_LARAVEL_REDIS', '') !== '1') return null;
        return \App\redis();
    }
}

final class ConcurrencyLimiterMockThatDoesntRelease extends ConcurrencyLimiter {
    <<__Override>>
    protected async function release(
        string $_key,
        string $_id,
    ): Awaitable<void> {}
}

<<__EntryPoint>>
async function laravel_redis_concurrent_limiter_test(): Awaitable<void> {
    await (new ConcurrentLimiterTest())->run();
}
