namespace Hacklar\Test\Laravel\Integration\Console\Scheduling;

use namespace HH\Lib\IO;
use type Hacklar\Clock;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type HH\Lib\Ref;
use type Illuminate\Cache\{CacheManager, Repository};
use type Illuminate\Console\{Application as Artisan, OutputStyle};
use type Illuminate\Console\Scheduling\{
    CallbackEvent,
    Schedule,
    ScheduleInterruptCommand,
    SchedulePauseCommand,
    ScheduleRunCommand,
};
use type Illuminate\Container\Container;
use type Illuminate\Support\Sleep;

/**
 * Port of laravel/framework tests/Integration/Console/Scheduling/SubMinuteSchedulingTest.php.
 *
 * The schedule, the cache and schedule:run share a container with an array
 * cache and a frozen Hacklar\Clock (Carbon::setTestNow); the clock starts
 * at the start of a minute. artisan('schedule:run') runs ScheduleRunCommand
 * through a console Application and returns its output. whenFakingSleep()
 * callbacks are async, so they await the schedule:interrupt and
 * schedule:pause commands. The application's maintenance mode is
 * SubMinuteSchedulingTestApplication, which artisan('down') and
 * artisan('up') switch on and off. The frequency provider names the
 * frequency, which frequency() applies (Laravel calls it dynamically).
 * Nothing is left out.
 */
final class SubMinuteSchedulingTest extends TestCase {
    const int START = 1704725100;

    private Clock $clock;
    private Container $container;
    private Schedule $schedule;
    private SubMinuteSchedulingTestApplication $app;

    public function __construct() {
        $this->clock = new Clock('UTC', self::START);
        $this->container = self::services($this->clock);
        $this->schedule = new Schedule(null, $this->container);
        $this->app = new SubMinuteSchedulingTestApplication();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->clock = new Clock('UTC', self::START);
        $this->container = self::services($this->clock);
        $this->schedule = new Schedule(null, $this->container);
        $this->app = new SubMinuteSchedulingTestApplication();
    }

    private static function services(Clock $clock): Container {
        $container = new Container();
        $cache = new CacheManager(
            new Container(),
            shape(
                'default' => 'array',
                'stores' => dict['array' => shape('driver' => 'array')],
            ),
            null,
            $clock,
        );
        $container->instance<\Illuminate\Contracts\Cache\Factory>($cache);
        $container->instance<Repository>($cache->store());
        $container->instance<Clock>($clock);
        return $container;
    }

    <<__Override>>
    protected function tearDown(): void {
        Sleep::fake(false);
    }

    public async function test_it_doesnt_wait_for_sub_minute_events_when_nothing_is_scheduled(
    ): Awaitable<void> {
        Sleep::fake();

        self::assertStringContainsString(
            'No scheduled commands are ready to run.',
            await $this->runSchedule(),
        );

        Sleep::assertNeverSlept();
    }

    public async function test_it_doesnt_wait_for_sub_minute_events_when_none_are_scheduled(
    ): Awaitable<void> {
        $this->schedule->call(async () ==> true)->everyMinute();

        Sleep::fake();

        self::assertStringContainsString(
            'Running [Callback]',
            await $this->runSchedule(),
        );

        Sleep::assertNeverSlept();
    }

    <<DataProvider('frequencyProvider')>>
    public async function test_it_runs_sub_minute_callbacks(
        string $frequency,
        int $expectedRuns,
    ): Awaitable<void> {
        $runs = new Ref(0);
        self::frequency(
            $this->schedule->call(async () ==> {
                $runs->value++;
            }),
            $frequency,
        );

        $this->fakeSleepAdvancingTheClock();

        self::assertStringContainsString(
            'Running [Callback]',
            await $this->runSchedule(),
        );

        Sleep::assertSleptTimes(600);
        self::assertSame($expectedRuns, $runs->value);
    }

    public async function test_it_runs_multiple_sub_minute_callbacks(
    ): Awaitable<void> {
        $everySecondRuns = new Ref(0);
        $this->schedule
            ->call(async () ==> {
                $everySecondRuns->value++;
            })
            ->everySecond();

        $everyThirtySecondsRuns = new Ref(0);
        $this->schedule
            ->call(async () ==> {
                $everyThirtySecondsRuns->value++;
            })
            ->everyThirtySeconds();

        $this->fakeSleepAdvancingTheClock();

        self::assertStringContainsString(
            'Running [Callback]',
            await $this->runSchedule(),
        );

        Sleep::assertSleptTimes(600);
        self::assertSame(60, $everySecondRuns->value);
        self::assertSame(2, $everyThirtySecondsRuns->value);
    }

    public async function test_sub_minute_scheduling_can_be_interrupted(
    ): Awaitable<void> {
        $runs = new Ref(0);
        $this->schedule
            ->call(async () ==> {
                $runs->value++;
            })
            ->everySecond();

        $this->fakeSleepAdvancingTheClock(async $elapsed ==> {
            if ($elapsed >= 30) {
                $output = new IO\MemoryHandle();
                $command = new ScheduleInterruptCommand(
                    $this->container->make<Repository>(),
                    $this->clock,
                );
                $command->setOutput(self::output($output));
                await $command->handle();
                self::assertStringContainsString(
                    'Broadcasting schedule interrupt signal.',
                    $output->getBuffer(),
                );
            }
        });

        self::assertStringContainsString(
            'Running [Callback]',
            await $this->runSchedule(),
        );

        Sleep::assertSleptTimes(300);
        self::assertSame(30, $runs->value);
        self::assertSame(30, $this->clock->timestamp() - self::START);
    }

    public async function test_sub_minute_events_stop_for_the_rest_of_the_minute_once_maintenance_mode_is_enabled(
    ): Awaitable<void> {
        $runs = new Ref(0);
        $this->schedule
            ->call(async () ==> {
                $runs->value++;
            })
            ->everySecond();

        $this->fakeSleepAdvancingTheClock(async $elapsed ==> {
            if ($elapsed >= 30 && !$this->app->down) {
                $this->app->down = true;
            }
            if ($elapsed >= 40 && $this->app->down) {
                $this->app->down = false;
            }
        });

        self::assertStringContainsString(
            'Running [Callback]',
            await $this->runSchedule(),
        );

        Sleep::assertSleptTimes(600);
        self::assertSame(30, $runs->value);
    }

    public async function test_sub_minute_events_can_be_run_in_maintenance_mode(
    ): Awaitable<void> {
        $runs = new Ref(0);
        $this->schedule
            ->call(async () ==> {
                $runs->value++;
            })
            ->everySecond()
            ->evenInMaintenanceMode();

        $this->fakeSleepAdvancingTheClock(async $elapsed ==> {
            if ($elapsed >= 30 && !$this->app->down) {
                $this->app->down = true;
            }
        });

        self::assertStringContainsString(
            'Running [Callback]',
            await $this->runSchedule(),
        );

        Sleep::assertSleptTimes(600);
        self::assertSame(60, $runs->value);
    }

    public async function test_sub_minute_events_can_be_run_when_schedule_is_paused(
    ): Awaitable<void> {
        $runs = new Ref(0);
        $this->schedule
            ->call(async () ==> {
                $runs->value++;
            })
            ->everySecond()
            ->evenWhenPaused();

        $this->fakeSleepAdvancingTheClock(async $elapsed ==> {
            await $this->pauseAfterThirtySeconds($elapsed);
        });

        self::assertStringContainsString(
            'Running [Callback]',
            await $this->runSchedule(),
        );

        Sleep::assertSleptTimes(600);
        self::assertSame(60, $runs->value);
    }

    public async function test_sub_minute_events_stop_for_the_rest_of_the_minute_once_schedule_is_paused(
    ): Awaitable<void> {
        $runs = new Ref(0);
        $this->schedule
            ->call(async () ==> {
                $runs->value++;
            })
            ->everySecond();

        $this->fakeSleepAdvancingTheClock(async $elapsed ==> {
            await $this->pauseAfterThirtySeconds($elapsed);
        });

        self::assertStringContainsString(
            'Running [Callback]',
            await $this->runSchedule(),
        );

        Sleep::assertSleptTimes(600);
        self::assertSame(30, $runs->value);
    }

    public async function test_sub_minute_scheduling_respects_filters(
    ): Awaitable<void> {
        $runs = new Ref(0);
        $this->schedule
            ->call(async () ==> {
                $runs->value++;
            })
            ->everySecond()
            ->when(async $_ ==> $this->clock->timestamp() % 2 === 0);

        $this->fakeSleepAdvancingTheClock();

        self::assertStringContainsString(
            'Running [Callback]',
            await $this->runSchedule(),
        );

        Sleep::assertSleptTimes(600);
        self::assertSame(30, $runs->value);
    }

    public async function test_sub_minute_scheduling_can_run_on_one_server(
    ): Awaitable<void> {
        $runs = new Ref(0);
        $this->schedule
            ->call(async () ==> {
                $runs->value++;
            })
            ->everySecond()
            ->name('test')
            ->onOneServer();

        $this->fakeSleepAdvancingTheClock();

        self::assertStringContainsString(
            'Running [test]',
            await $this->runSchedule(clone $this->schedule),
        );

        Sleep::assertSleptTimes(600);
        self::assertSame(60, $runs->value);

        // Fake a second server running at the same minute.
        $this->clock
            ->setTestNow(new \DateTimeImmutable('@'.(string)self::START));

        self::assertStringContainsString(
            'Skipping [test]',
            await $this->runSchedule(clone $this->schedule),
        );

        Sleep::assertSleptTimes(1200);
        self::assertSame(60, $runs->value);
    }

    public function frequencyProvider(): dict<string, (string, int)> {
        return dict[
            'everySecond' => tuple('everySecond', 60),
            'everyTwoSeconds' => tuple('everyTwoSeconds', 30),
            'everyFiveSeconds' => tuple('everyFiveSeconds', 12),
            'everyTenSeconds' => tuple('everyTenSeconds', 6),
            'everyFifteenSeconds' => tuple('everyFifteenSeconds', 4),
            'everyTwentySeconds' => tuple('everyTwentySeconds', 3),
            'everyThirtySeconds' => tuple('everyThirtySeconds', 2),
        ];
    }

    private static function frequency(
        CallbackEvent $event,
        string $frequency,
    ): void {
        switch ($frequency) {
            case 'everySecond':
                $event->everySecond();
                break;
            case 'everyTwoSeconds':
                $event->everyTwoSeconds();
                break;
            case 'everyFiveSeconds':
                $event->everyFiveSeconds();
                break;
            case 'everyTenSeconds':
                $event->everyTenSeconds();
                break;
            case 'everyFifteenSeconds':
                $event->everyFifteenSeconds();
                break;
            case 'everyTwentySeconds':
                $event->everyTwentySeconds();
                break;
            default:
                $event->everyThirtySeconds();
        }
    }

    // Sleep::fake() with a callback that moves the test clock on by each
    // faked sleep, then runs $then with the seconds since the start.
    private function fakeSleepAdvancingTheClock(
        ?(function(int): Awaitable<void>) $then = null,
    ): void {
        Sleep::fake();
        Sleep::whenFakingSleep(async $duration ==> {
            $this->clock->advanceMicroseconds($duration);
            if ($then is nonnull)
                await $then($this->clock->timestamp() - self::START);
        });
    }

    private async function pauseAfterThirtySeconds(
        int $elapsed,
    ): Awaitable<void> {
        $cache = $this->container->make<Repository>();
        if ($elapsed < 30) return;
        if (!await $cache->has('illuminate:schedule:paused')) {
            $command = new SchedulePauseCommand(
                $cache,
                $this->schedule->eventDispatcher(),
            );
            $command->setOutput(self::output(new IO\MemoryHandle()));
            await $command->handle();
        }
    }

    private async function runSchedule(
        ?Schedule $schedule = null,
    ): Awaitable<string> {
        $console = new Artisan();
        (
            new ScheduleRunCommand(
                $schedule ?? $this->schedule,
                $this->container->make<Repository>(),
                $this->app,
                $this->container,
                null,
                $this->clock,
            )
        )->register($console);
        $output = new IO\MemoryHandle();
        $status =
            await $console->run(vec['schedule:run'], self::output($output));
        self::assertSame(0, $status);
        return $output->getBuffer();
    }

    private static function output(IO\MemoryHandle $output): OutputStyle {
        return OutputStyle::scripted(
            new IO\MemoryHandle(),
            $output,
            new IO\MemoryHandle(),
            false,
        );
    }
}

// The application's environment and maintenance mode, which
// artisan('down') and artisan('up') switch.
final class SubMinuteSchedulingTestApplication
    implements \HackCompat\Foundation\ApplicationEnvironment {
    public bool $down = false;

    public function environment(): string {
        return 'testing';
    }

    public async function isDownForMaintenance(): Awaitable<bool> {
        return $this->down;
    }
}

<<__EntryPoint>>
async function laravel_integration_console_scheduling_sub_minute_scheduling_test(
): Awaitable<void> {
    await (new SubMinuteSchedulingTest())->run();
}
