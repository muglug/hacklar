namespace Hacklar\Test\Laravel\Integration\Console\Scheduling;

use namespace HH\Lib\{C, IO};
use type Hacklar\Clock;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Cache\{CacheManager, Repository};
use type Illuminate\Console\{Application as Artisan, OutputStyle};
use type Illuminate\Console\Events\{
    ScheduledTaskFailed,
    ScheduledTaskFinished,
    ScheduledTaskSkipped,
    ScheduledTaskStarting,
};
use type Illuminate\Console\Scheduling\{
    CacheSchedulingMutex,
    Event,
    EventMutex,
    Schedule,
    ScheduledTaskSkipReason,
    ScheduleRunCommand,
    SchedulingEvent,
};
use type Illuminate\Container\Container;
use type Hacklar\Test\Laravel\Console\Scheduling\FakeApplication;

/**
 * Port of laravel/framework tests/Integration/Console/Scheduling/ScheduleRunCommandTest.php.
 *
 * The schedule and schedule:run share a container with an array cache and
 * a frozen Hacklar\Clock (Carbon::setTestNow). Event::fake() and
 * Event::assertDispatched() become a listener on the schedule's typed
 * event dispatcher recording the events. exec() events run their shell
 * command; background ones start it and return. artisan('schedule:run')
 * runs ScheduleRunCommand through a console Application.
 *
 * Left out: test_repeat_events_does_not_mutate_started_at reads and invokes
 * protected members through reflection; startedAt is an immutable
 * DateTimeImmutable here, so repeatEvents() cannot change it.
 */
final class ScheduleRunCommandTest extends TestCase {
    private Clock $clock;
    private Container $container;

    public function __construct() {
        $this->clock = new Clock('UTC', 1704725100);
        $this->container = self::services($this->clock);
    }

    <<__Override>>
    protected function setUp(): void {
        $this->clock = new Clock('UTC', 1704725100);
        $this->container = self::services($this->clock);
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

    public async function test_failing_command_in_foreground_triggers_event(
    ): Awaitable<void> {
        list($schedule, $events) = $this->schedule();
        $task = $schedule->exec('exit 1')->everyMinute();
        $task->when(async $_ ==> true);

        await $this->artisan($schedule);

        self::assertDispatched<ScheduledTaskStarting>($events);
        self::assertDispatched<ScheduledTaskFinished>($events);
        self::assertTrue(C\any(
            $events->value,
            $event ==> $event is ScheduledTaskFailed &&
                $event->task === $task &&
                $event->exception->getMessage() ===
                    'Scheduled command [exit 1] failed with exit code [1].' &&
                $event->runtime is float,
        ));
    }

    public async function test_failing_command_in_background_does_not_trigger_event(
    ): Awaitable<void> {
        list($schedule, $events) = $this->schedule();
        $task = $schedule->exec('exit 1')->everyMinute()->runInBackground();
        $task->when(async $_ ==> true);

        await $this->artisan($schedule);

        self::assertDispatched<ScheduledTaskStarting>($events);
        self::assertDispatched<ScheduledTaskFinished>($events);
        self::assertNotDispatched<ScheduledTaskFailed>($events);
    }

    public async function test_successful_command_does_not_trigger_event(
    ): Awaitable<void> {
        list($schedule, $events) = $this->schedule();
        $task = $schedule->exec('exit 0')->everyMinute();
        $task->when(async $_ ==> true);

        await $this->artisan($schedule);

        self::assertDispatched<ScheduledTaskStarting>($events);
        self::assertDispatched<ScheduledTaskFinished>($events);
        self::assertNotDispatched<ScheduledTaskFailed>($events);
    }

    public async function test_command_with_no_explicit_return_does_not_trigger_event(
    ): Awaitable<void> {
        list($schedule, $events) = $this->schedule();
        $task = $schedule->exec('true')->everyMinute();
        $task->when(async $_ ==> true);

        await $this->artisan($schedule);

        self::assertDispatched<ScheduledTaskStarting>($events);
        self::assertDispatched<ScheduledTaskFinished>($events);
        self::assertNotDispatched<ScheduledTaskFailed>($events);
    }

    public async function test_successful_command_in_background_does_not_trigger_event(
    ): Awaitable<void> {
        list($schedule, $events) = $this->schedule();
        $task = $schedule->exec('exit 0')->everyMinute()->runInBackground();
        $task->when(async $_ ==> true);

        await $this->artisan($schedule);

        self::assertDispatched<ScheduledTaskStarting>($events);
        self::assertDispatched<ScheduledTaskFinished>($events);
        self::assertNotDispatched<ScheduledTaskFailed>($events);
    }

    public async function test_overlapping_task_finished_event_indicates_skipped(
    ): Awaitable<void> {
        $this->container
            ->instance<EventMutex>(new ScheduleRunCommandTestHeldMutex());

        $ran = new Ref(false);
        list($schedule, $events) = $this->schedule();
        $task = $schedule->call(async () ==> {
            $ran->value = true;
        })
            ->name('test')
            ->withoutOverlapping()
            ->everyMinute();

        await $this->artisan($schedule);

        self::assertTrue(C\any(
            $events->value,
            $event ==>
                $event is ScheduledTaskStarting && $event->task === $task,
        ));
        self::assertTrue(C\any(
            $events->value,
            $event ==> $event is ScheduledTaskFinished &&
                $event->task === $task &&
                $event->task->skippedBecauseOverlapping,
        ));
        self::assertNotDispatched<ScheduledTaskFailed>($events);
        self::assertFalse($ran->value);
    }

    public async function test_task_skipped_event_is_dispatched_when_task_ran_on_another_server(
    ): Awaitable<void> {
        $ran = new Ref(false);
        list($schedule, $events) = $this->schedule();
        $task = $schedule->call(async () ==> {
            $ran->value = true;
        })
            ->name('test')
            ->onOneServer()
            ->everyMinute();

        await (
            new CacheSchedulingMutex(
                $this->container->make<\Illuminate\Contracts\Cache\Factory>(),
            )
        )->create($task, $this->clock->now());

        await $this->artisan($schedule);

        self::assertTrue(C\any(
            $events->value,
            $event ==> $event is ScheduledTaskSkipped &&
                $event->task === $task &&
                $event->reason === ScheduledTaskSkipReason::RanOnAnotherServer,
        ));
        self::assertNotDispatched<ScheduledTaskStarting>($events);
        self::assertNotDispatched<ScheduledTaskFinished>($events);
        self::assertFalse($ran->value);
    }

    public async function test_task_skipped_event_is_dispatched_when_condition_is_not_met(
    ): Awaitable<void> {
        list($schedule, $events) = $this->schedule();
        $task = $schedule->call(async () ==> null)
            ->everyMinute()
            ->when(async $_ ==> false);

        await $this->artisan($schedule);

        self::assertTrue(C\any(
            $events->value,
            $event ==> $event is ScheduledTaskSkipped &&
                $event->task === $task &&
                $event->reason === ScheduledTaskSkipReason::ConditionNotMet,
        ));
    }

    public async function test_command_with_no_explicit_return_in_background_does_not_trigger_event(
    ): Awaitable<void> {
        list($schedule, $events) = $this->schedule();
        $task = $schedule->exec('true')->everyMinute()->runInBackground();
        $task->when(async $_ ==> true);

        await $this->artisan($schedule);

        self::assertDispatched<ScheduledTaskStarting>($events);
        self::assertDispatched<ScheduledTaskFinished>($events);
        self::assertNotDispatched<ScheduledTaskFailed>($events);
    }

    // A schedule over the container, and the events it dispatches.
    private function schedule(): (Schedule, Ref<vec<SchedulingEvent>>) {
        $schedule = new Schedule(null, $this->container);
        $events = new Ref(vec<SchedulingEvent>[]);
        $schedule->eventDispatcher()->listen(async $event ==> {
            $events->value[] = $event;
            return null;
        });
        return tuple($schedule, $events);
    }

    private async function artisan(Schedule $schedule): Awaitable<void> {
        $console = new Artisan();
        (
            new ScheduleRunCommand(
                $schedule,
                $this->container->make<Repository>(),
                new FakeApplication('testing'),
                $this->container,
                null,
                $this->clock,
            )
        )->register($console);
        $status = await $console->run(
            vec['schedule:run'],
            OutputStyle::scripted(
                new IO\MemoryHandle(),
                new IO\MemoryHandle(),
                new IO\MemoryHandle(),
                false,
            ),
        );
        self::assertSame(0, $status);
    }

    private static function assertDispatched<<<__Enforceable>> reify T>(
        Ref<vec<SchedulingEvent>> $events,
    ): void {
        self::assertTrue(
            C\any($events->value, $event ==> $event is T),
            'The expected event was not dispatched.',
        );
    }

    private static function assertNotDispatched<<<__Enforceable>> reify T>(
        Ref<vec<SchedulingEvent>> $events,
    ): void {
        self::assertFalse(
            C\any($events->value, $event ==> $event is T),
            'An unexpected event was dispatched.',
        );
    }
}

// An event mutex that is always held by another process.
final class ScheduleRunCommandTestHeldMutex implements EventMutex {
    public async function create(Event $_event): Awaitable<bool> {
        return false;
    }

    public async function exists(Event $_event): Awaitable<bool> {
        return false;
    }

    public async function forget(Event $_event): Awaitable<void> {}
}

<<__EntryPoint>>
async function laravel_integration_console_scheduling_schedule_run_command_test(
): Awaitable<void> {
    await (new ScheduleRunCommandTest())->run();
}
