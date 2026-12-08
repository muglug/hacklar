namespace Hacklar\Test\Laravel\Foundation\Testing;

use type Hacklar\Clock;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\Testing\Wormhole;

/**
 * Port of laravel/framework tests/Foundation/Testing/WormholeTest.php.
 *
 * The Wormhole moves a Hacklar\Clock, which it is given, rather than
 * Carbon's global test time; its times are immutable, so
 * testCarbonImmutableCompatibility checks the same with the clock's
 * DateTimeImmutable values.
 */
final class WormholeTest extends TestCase {
    public function testCanTravelBackToPresent(): void {
        $clock = new Clock();
        $present = $clock->now();
        $future = $clock->now()->modify('+10 days');
        (new Wormhole(10, $clock))->days();
        self::assertEquals(
            $future->format('Y-m-d'),
            $clock->now()->format('Y-m-d'),
        );
        self::assertEquals(
            $present->format('Y-m-d'),
            Wormhole::back($clock)->format('Y-m-d'),
        );
    }

    public function testCarbonImmutableCompatibility(): void {
        $clock = new Clock();
        $present = $clock->now();
        $future = $present->modify('+10 days');
        (new Wormhole(10, $clock))->days();
        self::assertNotEquals(
            $future->format('Y-m-d'),
            $present->format('Y-m-d'),
        );
        self::assertEquals(
            $future->format('Y-m-d'),
            $clock->now()->format('Y-m-d'),
        );
    }

    public function testItCanTravelByMicroseconds(): void {
        $clock = new Clock();
        $clock->setTestNow(new \DateTimeImmutable('2000-01-01 00:00:00'));
        (new Wormhole(1, $clock))->microsecond();
        self::assertSame(
            '2000-01-01 00:00:00.000001',
            $clock->preciseNow()->format('Y-m-d H:i:s.u'),
        );
        (new Wormhole(5, $clock))->microseconds();
        self::assertSame(
            '2000-01-01 00:00:00.000006',
            $clock->preciseNow()->format('Y-m-d H:i:s.u'),
        );
        $clock->setTestNow();
    }

    public function testCallbacksTravelBackAfterwards(): void {
        $clock = new Clock();
        $clock->setTestNow(new \DateTimeImmutable('2000-01-01 00:00:00'));
        $inside = (new Wormhole(2, $clock))->hours(
            () ==> $clock->now()->format('H:i'),
        );
        self::assertSame('02:00', $inside);
        self::assertFalse($clock->isFrozen());
    }
}

<<__EntryPoint>>
async function laravel_foundation_testing_wormhole_test(): Awaitable<void> {
    await (new WormholeTest())->run();
}
