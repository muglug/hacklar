namespace Hacklar\Test\Laravel\Integration\Console\Scheduling;

use namespace HH\Lib\IO;
use type Hacklar\Clock;
use type Illuminate\Console\ManuallyFailedException;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{CacheManager, Repository};
use type Illuminate\Console\OutputStyle;
use type Illuminate\Console\Scheduling\{Schedule, ScheduleInterruptCommand};
use type Illuminate\Container\Container;

/**
 * Port of laravel/framework tests/Integration/Console/Scheduling/ScheduleInterruptCommandTest.php.
 *
 * The schedule and the command share an array cache in a container, and a
 * frozen Hacklar\Clock stands in for Carbon's test clock.
 * artisan('schedule:interrupt') is the command's handle(); a failed
 * command throws ManuallyFailedException carrying the message Laravel prints.
 */
final class ScheduleInterruptCommandTest extends TestCase {
    private Clock $clock;
    private Container $container;

    public function __construct() {
        $this->clock = new Clock('UTC', 1704725100);
        $this->container = new Container();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->clock = new Clock('UTC', 1704725100);
        $this->container = new Container();
        $cache = new CacheManager(
            new Container(),
            shape(
                'default' => 'array',
                'stores' => dict['array' => shape('driver' => 'array')],
            ),
            null,
            $this->clock,
        );
        $this->container
            ->instance<\Illuminate\Contracts\Cache\Factory>($cache);
        $this->container->instance<Repository>($cache->store());
    }

    <<__Override>>
    protected function tearDown(): void {
        Schedule::$interruptible = true;
    }

    public async function testInterruptsCommandsStartedBeforeIt(
    ): Awaitable<void> {
        $schedule = new Schedule(null, $this->container);
        $startedAt = $this->clock->now();
        $this->clock->advance(1);

        await $this->command()->handle();

        self::assertTrue(await $schedule->hasBeenInterruptedSince($startedAt));
        self::assertFalse(
            await $schedule->hasBeenInterruptedSince(
                $this->clock->now()->modify('+1 second'),
            ),
        );
    }

    public async function testReadsTheTimestampAsStoresSuchAsRedisReturnIt(
    ): Awaitable<void> {
        await $this->container
            ->make<Repository>()
            ->forever(
                'illuminate:schedule:interrupt',
                (string)\HH\Lib\Math\int_div(
                    $this->clock->microseconds(),
                    1000,
                ),
            );

        self::assertTrue(
            await (new Schedule(null, $this->container))
                ->hasBeenInterruptedSince(
                    $this->clock->now()->modify('-1 second'),
                ),
        );
    }

    public async function testDoesNotInterruptWhenInterruptingIsDisabled(
    ): Awaitable<void> {
        await $this->command()->handle();
        Schedule::$interruptible = false;

        self::assertFalse(
            await (new Schedule(null, $this->container))
                ->hasBeenInterruptedSince(
                    $this->clock->now()->modify('-1 minute'),
                ),
        );
    }

    public async function testFailsWhenInterruptingIsDisabled(
    ): Awaitable<void> {
        Schedule::$interruptible = false;

        await self::assertThrowsAsync(
            ManuallyFailedException::class,
            () ==> $this->command()->handle(),
            'Schedule interrupting is currently disabled.',
        );
        self::assertNull(
            await $this->container
                ->make<Repository>()
                ->get('illuminate:schedule:interrupt'),
        );
    }

    private function command(): ScheduleInterruptCommand {
        $command = new ScheduleInterruptCommand(
            $this->container->make<Repository>(),
            $this->clock,
        );
        $command->setOutput(OutputStyle::scripted(
            new IO\MemoryHandle(),
            new IO\MemoryHandle(),
            new IO\MemoryHandle(),
            false,
        ));
        return $command;
    }
}

<<__EntryPoint>>
async function laravel_integration_console_scheduling_schedule_interrupt_command_test(
): Awaitable<void> {
    await (new ScheduleInterruptCommandTest())->run();
}
