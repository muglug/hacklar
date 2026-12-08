namespace Hacklar\Test\Laravel\Redis;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Redis\LimiterTimeoutException;
use type Illuminate\Redis\Connections\Connection;
use type Illuminate\Redis\Limiters\DurationLimiter;

/**
 * Port of laravel/framework tests/Redis/DurationLimiterTest.php.
 *
 * The cases run against the configured server when TEST_LARAVEL_REDIS=1
 * (make test-redis sets it), each with a random key name. Laravel's
 * block($timeout, $callback) is blockWith() here; block($timeout) without
 * a callback returns true, as Laravel's does.
 */
final class DurationLimiterTest extends TestCase {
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
        await (new DurationLimiter($redis, $key, 2, 2))->blockWith(
            0,
            $this->push(1),
        );
        await (new DurationLimiter($redis, $key, 2, 2))->blockWith(
            0,
            $this->push(2),
        );
        try {
            await (new DurationLimiter($redis, $key, 2, 2))
                ->blockWith(0, $this->push(3));
        } catch (\Throwable $e) {
            self::assertTrue($e is LimiterTimeoutException);
        }
        self::assertEquals(vec[1, 2], $this->store);
        await \HH\Asio\usleep(2000000);
        await (new DurationLimiter($redis, $key, 2, 2))->blockWith(
            0,
            $this->push(3),
        );
        self::assertEquals(vec[1, 2, 3], $this->store);
    }

    public async function testItFailsImmediatelyOrRetriesForAWhileBasedOnAGivenTimeout(
    ): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $key = self::key();
        await (new DurationLimiter($redis, $key, 1, 1))->blockWith(
            2,
            $this->push(1),
        );
        try {
            await (new DurationLimiter($redis, $key, 1, 1))
                ->blockWith(0, $this->push(2));
        } catch (\Throwable $e) {
            self::assertTrue($e is LimiterTimeoutException);
        }
        await (new DurationLimiter($redis, $key, 1, 1))->blockWith(
            2,
            $this->push(3),
        );
        self::assertEquals(vec[1, 3], $this->store);
    }

    public async function testItReturnsTheCallbackResult(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $limiter = new DurationLimiter($redis, self::key(), 1, 1);
        self::assertSame(
            'foo',
            await $limiter->blockWith(1, async () ==> 'foo'),
        );
    }

    public async function testAcquireSetsDecaysAtAndRemaining(
    ): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $limiter = new DurationLimiter($redis, self::key(), 2, 2);
        self::assertTrue(await $limiter->acquire());
        self::assertTrue($limiter->decaysAt >= \time());
        self::assertSame(1, $limiter->remaining);
        self::assertTrue(await $limiter->acquire());
        self::assertSame(0, $limiter->remaining);
        self::assertFalse(await $limiter->acquire());
        self::assertSame(0, $limiter->remaining);
    }

    public async function testTooManyAttemptsReportsCorrectly(
    ): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $limiter = new DurationLimiter($redis, self::key(), 2, 1);
        self::assertFalse(await $limiter->tooManyAttempts());
        self::assertTrue($limiter->decaysAt >= \time() + 1);
        self::assertSame(2, $limiter->remaining);
        self::assertTrue(await $limiter->acquire());
        self::assertTrue(await $limiter->acquire());
        self::assertTrue(await $limiter->tooManyAttempts());
        self::assertSame(0, \HH\Lib\Math\maxva(0, $limiter->remaining));
        await \HH\Asio\usleep(1100000);
        self::assertFalse(await $limiter->tooManyAttempts());
    }

    public async function testClearResetsLimiter(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $limiter = new DurationLimiter($redis, self::key(), 1, 2);
        self::assertTrue(await $limiter->acquire());
        self::assertFalse(await $limiter->acquire());
        await $limiter->clear();
        self::assertTrue(await $limiter->acquire());
    }

    public async function testBlockReturnsTrueWithoutCallback(
    ): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $limiter = new DurationLimiter($redis, self::key(), 1, 1);
        self::assertTrue(await $limiter->block(1));
    }

    public async function testAcquireResetsAfterDecay(): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $limiter = new DurationLimiter($redis, self::key(), 1, 1);
        self::assertTrue(await $limiter->acquire());
        self::assertFalse(await $limiter->acquire());
        await \HH\Asio\usleep(1100000);
        self::assertTrue(await $limiter->acquire());
        self::assertSame(0, $limiter->remaining);
    }

    public async function testThrottleBuilderRunsTheCallback(
    ): Awaitable<void> {
        $redis = $this->redis();
        if ($redis is null) return;
        $result = await $redis->throttle(self::key())
            ->allow(1)
            ->every(5)
            ->block(1)
            ->then(async () ==> 'ran');
        self::assertSame('ran', $result);
    }

    private static function key(): string {
        return 'duration-limiter-test-'.\bin2hex(\random_bytes(8));
    }

    private function redis(): ?Connection {
        if (\App\setting('TEST_LARAVEL_REDIS', '') !== '1') return null;
        return \App\redis();
    }
}

<<__EntryPoint>>
async function laravel_redis_duration_limiter_test(): Awaitable<void> {
    await (new DurationLimiterTest())->run();
}
