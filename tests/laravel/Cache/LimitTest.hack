namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Test\Laravel\{TestCase, TestCaseList};
use type Illuminate\Cache\RateLimiting\{GlobalLimit, Limit};

// Port of laravel/framework tests/Cache/LimitTest.php (complete).
final class LimitTest extends TestCase {
    <<__Override>>
    public function tests(): TestCaseList {
        return vec[
            tuple('testConstructors', async () ==> $this->testConstructors()),
        ];
    }

    public function testConstructors(): void {
        $limit = new Limit('', 3, 1);
        self::assertSame(1, $limit->decaySeconds);
        self::assertSame(3, $limit->maxAttempts);

        $limit = Limit::perSecond(3);
        self::assertSame(1, $limit->decaySeconds);
        self::assertSame(3, $limit->maxAttempts);

        $limit = Limit::perSecond(3, 5);
        self::assertSame(5, $limit->decaySeconds);
        self::assertSame(3, $limit->maxAttempts);

        $limit = Limit::perMinute(3);
        self::assertSame(60, $limit->decaySeconds);
        self::assertSame(3, $limit->maxAttempts);

        $limit = Limit::perMinute(3, 4);
        self::assertSame(240, $limit->decaySeconds);
        self::assertSame(3, $limit->maxAttempts);

        $limit = Limit::perMinutes(2, 3);
        self::assertSame(120, $limit->decaySeconds);
        self::assertSame(3, $limit->maxAttempts);

        $limit = Limit::perHour(3);
        self::assertSame(3600, $limit->decaySeconds);
        self::assertSame(3, $limit->maxAttempts);

        $limit = Limit::perHour(3, 2);
        self::assertSame(7200, $limit->decaySeconds);
        self::assertSame(3, $limit->maxAttempts);

        $limit = Limit::perDay(3);
        self::assertSame(86400, $limit->decaySeconds);
        self::assertSame(3, $limit->maxAttempts);

        $limit = Limit::perDay(3, 5);
        self::assertSame(432000, $limit->decaySeconds);
        self::assertSame(3, $limit->maxAttempts);

        $limit = new GlobalLimit(3);
        self::assertSame(60, $limit->decaySeconds);
        self::assertSame(3, $limit->maxAttempts);
    }
}

<<__EntryPoint>>
async function laravel_cache_limit_test(): Awaitable<void> {
    await (new LimitTest())->run();
}
