namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Test\Laravel\{TestCase, TestCaseList};
use type Illuminate\Cache\RateLimiter;

/**
 * Port of laravel/framework tests/Cache/CacheRateLimiterTest.php.
 *
 * Left out: testHitHasNoMemoryLeak and
 * testIncrementWithCustomAmountHasNoMemoryLeak — they move Carbon's test
 * clock past the expiry, but the database cache store expires entries by
 * the system clock, which a test can't move.
 */
final class CacheRateLimiterTest extends TestCase {
    <<__Override>>
    public function tests(): TestCaseList {
        return vec[
            tuple(
                'testTooManyAttemptsReturnTrueIfAlreadyLockedOut',
                () ==> $this->testTooManyAttemptsReturnTrueIfAlreadyLockedOut(),
            ),
            tuple(
                'testHitProperlyIncrementsAttemptCount',
                () ==> $this->testHitProperlyIncrementsAttemptCount(),
            ),
            tuple(
                'testIncrementProperlyIncrementsAttemptCount',
                () ==> $this->testIncrementProperlyIncrementsAttemptCount(),
            ),
            tuple(
                'testDecrementProperlyDecrementsAttemptCount',
                () ==> $this->testDecrementProperlyDecrementsAttemptCount(),
            ),
            tuple(
                'testRemainingIsNotNegative',
                () ==> $this->testRemainingIsNotNegative(),
            ),
            tuple(
                'testRetriesLeftReturnsCorrectCount',
                () ==> $this->testRetriesLeftReturnsCorrectCount(),
            ),
            tuple(
                'testClearClearsTheCacheKeys',
                () ==> $this->testClearClearsTheCacheKeys(),
            ),
            tuple(
                'testAvailableInReturnsPositiveValues',
                () ==> $this->testAvailableInReturnsPositiveValues(),
            ),
            tuple(
                'testAttemptsCallbackReturnsTrue',
                () ==> $this->testAttemptsCallbackReturnsTrue(),
            ),
            tuple(
                'testAttemptsCallbackReturnsCallbackReturn',
                () ==> $this->testAttemptsCallbackReturnsCallbackReturn(),
            ),
            tuple(
                'testAttemptsCallbackReturnsFalse',
                () ==> $this->testAttemptsCallbackReturnsFalse(),
            ),
            tuple(
                'testKeysAreSanitizedFromUnicodeCharacters',
                () ==> $this->testKeysAreSanitizedFromUnicodeCharacters(),
            ),
            tuple(
                'testKeyIsSanitizedOnlyOnce',
                () ==> $this->testKeyIsSanitizedOnlyOnce(),
            ),
        ];
    }

    public async function testTooManyAttemptsReturnTrueIfAlreadyLockedOut(
    ): Awaitable<void> {
        $cache = await fresh_cache_repository();
        $rateLimiter = new RateLimiter($cache);
        await $cache->put('key', 1, 60);
        await $cache->put('key:timer', \time() + 60, 60);

        self::assertTrue(await $rateLimiter->tooManyAttempts('key', 1));
    }

    public async function testHitProperlyIncrementsAttemptCount(
    ): Awaitable<void> {
        $cache = await fresh_cache_repository();
        $rateLimiter = new RateLimiter($cache);
        await $rateLimiter->hit('key', 1);

        self::assertSame(1, await $rateLimiter->attempts('key'));
        self::assertTrue(await $cache->has('key:timer'));
    }

    public async function testIncrementProperlyIncrementsAttemptCount(
    ): Awaitable<void> {
        $rateLimiter = new RateLimiter(await fresh_cache_repository());
        await $rateLimiter->increment('key', 1, 5);

        self::assertSame(5, await $rateLimiter->attempts('key'));
    }

    public async function testDecrementProperlyDecrementsAttemptCount(
    ): Awaitable<void> {
        $rateLimiter = new RateLimiter(await fresh_cache_repository());
        await $rateLimiter->decrement('key', 1, 5);

        self::assertSame(-5, await $rateLimiter->attempts('key'));
    }

    public async function testRemainingIsNotNegative(): Awaitable<void> {
        $cache = await fresh_cache_repository();
        $rateLimiter = new RateLimiter($cache);
        await $cache->put('key', 5, 60);

        self::assertSame(0, await $rateLimiter->remaining('key', 3));
        self::assertSame(0, await $rateLimiter->retriesLeft('key', 3));
    }

    public async function testRetriesLeftReturnsCorrectCount(
    ): Awaitable<void> {
        $cache = await fresh_cache_repository();
        $rateLimiter = new RateLimiter($cache);
        await $cache->put('key', 3, 60);

        self::assertSame(2, await $rateLimiter->retriesLeft('key', 5));
    }

    public async function testClearClearsTheCacheKeys(): Awaitable<void> {
        $cache = await fresh_cache_repository();
        $rateLimiter = new RateLimiter($cache);
        await $rateLimiter->hit('key', 60);

        await $rateLimiter->clear('key');

        self::assertFalse(await $cache->has('key'));
        self::assertFalse(await $cache->has('key:timer'));
    }

    public async function testAvailableInReturnsPositiveValues(
    ): Awaitable<void> {
        $cache = await fresh_cache_repository();
        $rateLimiter = new RateLimiter($cache);
        await $cache->put('key:timer:timer', \time() - 60, 60);

        self::assertSame(0, await $rateLimiter->availableIn('key:timer'));
        self::assertSame(0, await $rateLimiter->availableIn('missing:timer'));
    }

    public async function testAttemptsCallbackReturnsTrue(): Awaitable<void> {
        $rateLimiter = new RateLimiter(await fresh_cache_repository());
        $executed = new \HH\Lib\Ref(false);

        await $rateLimiter->attempt(
            'key',
            1,
            async () ==> {
                $executed->value = true;
                return null;
            },
            1,
        );

        self::assertTrue($executed->value);
        self::assertSame(1, await $rateLimiter->attempts('key'));
    }

    public async function testAttemptsCallbackReturnsCallbackReturn(
    ): Awaitable<void> {
        $rateLimiter = new RateLimiter(await fresh_cache_repository());
        self::assertSame(
            'foo',
            await $rateLimiter->attempt('key', 6, async () ==> 'foo', 1),
        );
        self::assertFalse(
            await $rateLimiter->attempt('key', 6, async () ==> false, 1),
        );
        self::assertSame(
            vec[],
            await $rateLimiter->attempt('key', 6, async () ==> vec[], 1),
        );
        self::assertSame(
            0,
            await $rateLimiter->attempt('key', 6, async () ==> 0, 1),
        );
        self::assertSame(
            0.0,
            await $rateLimiter->attempt('key', 6, async () ==> 0.0, 1),
        );
        self::assertSame(
            '',
            await $rateLimiter->attempt('key', 6, async () ==> '', 1),
        );

        self::assertSame(6, await $rateLimiter->attempts('key'));
    }

    public async function testAttemptsCallbackReturnsFalse(): Awaitable<void> {
        $cache = await fresh_cache_repository();
        $rateLimiter = new RateLimiter($cache);
        await $cache->put('key', 2, 60);
        await $cache->put('key:timer', \time() + 60, 60);

        $executed = new \HH\Lib\Ref(false);

        self::assertFalse(await $rateLimiter->attempt(
            'key',
            1,
            async () ==> {
                $executed->value = true;
                return null;
            },
            1,
        ));
        self::assertFalse($executed->value);
    }

    public async function testKeysAreSanitizedFromUnicodeCharacters(
    ): Awaitable<void> {
        $cache = await fresh_cache_repository();
        $rateLimiter = new RateLimiter($cache);
        await $cache->put('john', 1, 60);
        await $cache->put('john:timer', \time() + 60, 60);

        self::assertTrue(await $rateLimiter->tooManyAttempts('jôhn', 1));
    }

    public async function testKeyIsSanitizedOnlyOnce(): Awaitable<void> {
        $cache = await fresh_cache_repository();
        $rateLimiter = new RateLimiter($cache);
        $key = "john'doe";
        $cleanedKey = $rateLimiter->cleanRateLimiterKey($key);

        await $cache->put($cleanedKey, 1, 60);
        await $cache->put($cleanedKey.':timer', \time() + 60, 60);

        self::assertTrue(await $rateLimiter->tooManyAttempts($key, 1));
    }
}

<<__EntryPoint>>
async function laravel_cache_cache_rate_limiter_test(): Awaitable<void> {
    await (new CacheRateLimiterTest())->run();
}
