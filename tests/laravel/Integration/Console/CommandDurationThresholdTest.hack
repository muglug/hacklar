namespace Hacklar\Test\Laravel\Integration\Console;

use namespace HH\Lib\IO;
use type Hacklar\Clock;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Console\{Application as Artisan, OutputStyle};
use type Illuminate\Foundation\Console\Kernel;

/**
 * Port of laravel/framework tests/Integration/Console/CommandDurationThresholdTest.php.
 *
 * The console kernel times the command lifecycle with the Hacklar\Clock it
 * is given, which the test freezes and advances where Laravel calls
 * Carbon::setTestNow(); the clock's zone stands in for app.timezone. The
 * input is the argument vector, and the threshold is in milliseconds.
 *
 * Left out:
 * - testItCanExceedThresholdWhenSpecifyingDurationAsDateTime and
 *   testItCanStayUnderThresholdWhenSpecifyingDurationAsDateTime: the
 *   threshold is a number of milliseconds; Hack has no
 *   DateTimeInterface|CarbonInterval|int union to accept.
 */
final class CommandDurationThresholdTest extends TestCase {
    public async function testItCanHandleExceedingCommandDuration(
    ): Awaitable<void> {
        await $this->assertCalledAfter(1001, 1000, true);
    }

    public async function testItDoesntCallWhenExactlyThresholdDuration(
    ): Awaitable<void> {
        await $this->assertCalledAfter(1000, 1000, false);
    }

    public async function testItProvidesArgsToHandler(): Awaitable<void> {
        list($kernel, $clock) = self::kernel();
        $input = vec['foo'];
        $args = new Ref(null);
        $kernel->whenCommandLifecycleIsLongerThan(
            0,
            ($startedAt, $input, $status) ==> {
                $args->value = tuple($startedAt, $input, $status);
            },
        );
        $startedAt = $clock->preciseNow();

        await $kernel->handle($input, self::output());
        $clock->advanceMicroseconds(1000000);
        await $kernel->terminate($input, 21);

        $received = $args->value as nonnull;
        self::assertEquals(
            $startedAt->getTimestamp(),
            $received[0]->getTimestamp(),
        );
        self::assertSame($input, $received[1]);
        self::assertSame(21, $received[2]);
    }

    public async function testItCanExceedThresholdWhenSpecifyingDurationAsMilliseconds(
    ): Awaitable<void> {
        await $this->assertCalledAfter(1001, 1000, true);
    }

    public async function testItCanStayUnderThresholdWhenSpecifyingDurationAsMilliseconds(
    ): Awaitable<void> {
        await $this->assertCalledAfter(1000, 1000, false);
    }

    public async function testItClearsStartTimeAfterHandlingCommand(
    ): Awaitable<void> {
        list($kernel, $_clock) = self::kernel();
        $input = vec['foo'];

        self::assertNull($kernel->commandStartedAt());
        await $kernel->handle($input, self::output());
        self::assertNotNull($kernel->commandStartedAt());
        await $kernel->terminate($input, 21);
        self::assertNull($kernel->commandStartedAt());
    }

    public async function testUsesTheConfiguredDateTimezone(): Awaitable<void> {
        list($kernel, $clock) = self::kernel('Australia/Melbourne');
        $startedAt = new Ref(null);
        $kernel->whenCommandLifecycleIsLongerThan(0, ($started, $_, $_) ==> {
            $startedAt->value = $started;
        });
        $input = vec['foo'];

        await $kernel->handle($input, self::output());
        $clock->advanceMicroseconds(60000000);
        await $kernel->terminate($input, 21);

        self::assertSame(
            'Australia/Melbourne',
            ($startedAt->value as nonnull)->format('e'),
        );
    }

    public async function testItHandlesCallingTerminateWithoutHandle(
    ): Awaitable<void> {
        list($kernel, $_clock) = self::kernel();
        await $kernel->terminate(vec['foo'], 21);

        // this is a placeholder just to show that the above did not throw
        // an exception.
        self::assertTrue(true);
    }

    private async function assertCalledAfter(
        int $elapsedMilliseconds,
        int $threshold,
        bool $expected,
    ): Awaitable<void> {
        list($kernel, $clock) = self::kernel();
        $input = vec['foo'];
        $called = new Ref(false);
        $kernel->whenCommandLifecycleIsLongerThan($threshold, ($_, $_, $_) ==> {
            $called->value = true;
        });

        await $kernel->handle($input, self::output());
        self::assertFalse($called->value);

        $clock->advanceMicroseconds($elapsedMilliseconds * 1000);
        await $kernel->terminate($input, 21);
        self::assertSame($expected, $called->value);
    }

    private static function kernel(string $timezone = 'UTC'): (Kernel, Clock) {
        $clock = new Clock($timezone, 1704725100);
        $kernel = new Kernel(() ==> new Artisan(), null, null, $clock);
        $kernel->command('foo', async ($_, $_) ==> {});
        return tuple($kernel, $clock);
    }

    private static function output(): OutputStyle {
        return OutputStyle::scripted(
            new IO\MemoryHandle(),
            new IO\MemoryHandle(),
            new IO\MemoryHandle(),
            false,
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_console_command_duration_threshold_test(
): Awaitable<void> {
    await (new CommandDurationThresholdTest())->run();
}
