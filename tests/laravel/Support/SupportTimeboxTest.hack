namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\Timebox;

/**
 * Port of laravel/framework tests/Support/SupportTimeboxTest.php.
 *
 * The Mockery partial double that records usleep() is a named subclass
 * that counts its calls without sleeping. Callbacks are asynchronous, as
 * Timebox::call is.
 */
final class SupportTimeboxTest extends TestCase {
    public async function testMakeExecutesCallback(): Awaitable<void> {
        $ran = new \HH\Lib\Ref(false);
        await (new Timebox())->call(
            async $_ ==> {
                $ran->value = true;
            },
            0,
        );

        self::assertTrue($ran->value);
    }

    public async function testMakeWaitsForMicroseconds(): Awaitable<void> {
        $mock = new CountingTimebox();

        await $mock->call(async $_ ==> {}, 10000);

        self::assertSame(1, $mock->sleeps());
    }

    public async function testMakeShouldNotSleepWhenEarlyReturnHasBeenFlagged(
    ): Awaitable<void> {
        $mock = new CountingTimebox();
        await $mock->call(
            async $timebox ==> {
                $timebox->returnEarly();
            },
            10000,
        );

        self::assertSame(0, $mock->sleeps());
    }

    public async function testMakeShouldSleepWhenDontEarlyReturnHasBeenFlagged(
    ): Awaitable<void> {
        $mock = new CountingTimebox();

        await $mock->call(
            async $timebox ==> {
                $timebox->returnEarly();
                $timebox->dontReturnEarly();
            },
            10000,
        );

        self::assertSame(1, $mock->sleeps());
    }

    public async function testMakeWaitsForMicrosecondsWhenExceptionIsThrown(
    ): Awaitable<void> {
        $mock = new CountingTimebox();

        try {
            await $mock->call(
                async $_ ==> {
                    throw new \Exception('Exception within Timebox callback.');
                },
                10000,
            );
            self::fail('Expected the callback exception.');
        } catch (\Exception $e) {
            self::assertSame(
                'Exception within Timebox callback.',
                $e->getMessage(),
            );
        }
        self::assertSame(1, $mock->sleeps());
    }

    public async function testMakeShouldNotSleepWhenEarlyReturnHasBeenFlaggedAndExceptionIsThrown(
    ): Awaitable<void> {
        $mock = new CountingTimebox();

        try {
            await $mock->call(
                async $timebox ==> {
                    $timebox->returnEarly();
                    throw new \Exception('Exception within Timebox callback.');
                },
                10000,
            );
            self::fail('Expected the callback exception.');
        } catch (\Exception $e) {
            self::assertSame(
                'Exception within Timebox callback.',
                $e->getMessage(),
            );
        }
        self::assertSame(0, $mock->sleeps());
    }
}

// Each call works on a copy, so the copies share one counter.
final class CountingTimebox extends Timebox {
    private \HH\Lib\Ref<int> $count;

    public function __construct() {
        $this->count = new \HH\Lib\Ref(0);
    }

    public function sleeps(): int {
        return $this->count->value;
    }

    <<__Override>>
    protected async function usleep(int $_microseconds): Awaitable<void> {
        $this->count->value++;
    }
}

<<__EntryPoint>>
async function laravel_support_timebox_test(): Awaitable<void> {
    await (new SupportTimeboxTest())->run();
}
