namespace Hacklar\Test\Laravel\Foundation;

use type Hacklar\Clock;
use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;

/**
 * Port of laravel/framework tests/Foundation/FoundationInteractsWithTimeTest.php.
 *
 * The time helpers freeze the application's Hacklar\Clock, where Laravel
 * sets Carbon's test time: Carbon::hasTestNow() is the clock's isFrozen()
 * and Carbon::getTestNow() its preciseNow(). Laravel's $now->milliseconds
 * is the microsecond fraction's milliseconds.
 */
final class FoundationInteractsWithTimeTest extends ApplicationTestCase {
    public function testFreezeTimeReturnsFrozenTime(): void {
        $actual = $this->freezeTime();

        self::assertTrue($this->testClock()->isFrozen());
        self::assertInstanceOf(\DateTimeInterface::class, $actual);
        self::assertSame(
            ($actual as \DateTimeInterface)->format('U.u'),
            $this->testClock()->preciseNow()->format('U.u'),
        );
    }

    public function testFreezeTimeReturnsCallbackResult(): void {
        $actual = $this->freezeTime($_ ==> 12345);

        self::assertSame(12345, $actual);
        self::assertFalse($this->testClock()->isFrozen());
    }

    public function testFreezeTimeReturnsCallbackResultEvenWhenNull(): void {
        $actual = $this->freezeTime($_ ==> null);

        self::assertNull($actual);
        self::assertFalse($this->testClock()->isFrozen());
    }

    public function testFreezeSecondReturnsFrozenTime(): void {
        $actual = $this->freezeSecond();

        self::assertTrue($this->testClock()->isFrozen());
        self::assertInstanceOf(\DateTimeInterface::class, $actual);
        $actual = $actual as \DateTimeInterface;
        self::assertSame(
            $actual->format('U.u'),
            $this->testClock()->preciseNow()->format('U.u'),
        );
        self::assertSame(0, (int)$actual->format('v'));
    }

    public function testFreezeSecondReturnsCallbackResult(): void {
        $actual = $this->freezeSecond($_ ==> 12345);

        self::assertSame(12345, $actual);
        self::assertFalse($this->testClock()->isFrozen());
    }

    public function testFreezeSecondReturnsCallbackResultEvenWhenNull(): void {
        $actual = $this->freezeSecond($_ ==> null);

        self::assertNull($actual);
        self::assertFalse($this->testClock()->isFrozen());
    }

    private function testClock(): Clock {
        return $this->app()->get<Clock>();
    }
}

<<__EntryPoint>>
async function laravel_foundation_foundation_interacts_with_time_test(
): Awaitable<void> {
    await (new FoundationInteractsWithTimeTest())->run();
}
