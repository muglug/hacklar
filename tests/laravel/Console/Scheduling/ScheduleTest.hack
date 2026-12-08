namespace Hacklar\Test\Laravel\Console\Scheduling;

use namespace HH\Lib\Regex;
use type Hacklar\QueuedCommand;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type HH\Lib\Ref;
use type Illuminate\Console\Events\{ScheduledTaskFailed, ScheduledTaskFinished};
use type Illuminate\Console\Scheduling\{EventMutex, Schedule, SchedulingMutex};
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Bus\Command as BusCommand;

/**
 * Port of laravel/framework tests/Console/Scheduling/ScheduleTest.php.
 *
 * The schedule takes its container instead of the global one, and the
 * SchedulingMutex double is FakeSchedulingMutex. Jobs are bus commands: a
 * Hacklar\QueuedCommand is described by its job name (Laravel: the job
 * class or its displayName()) and a closure by "Closure"; the job cases
 * use those. The schedule's own event dispatcher stands in for the bound
 * Dispatcher in the whenTaskRunsLongerThan cases. Left out:
 * testJobIsNotInstantiatedIfSuppliedAsClassname (job() takes a bus
 * command, not a class name).
 */
final class ScheduleTest extends TestCase {
    private Container $container;

    public function __construct() {
        $this->container = self::newContainer();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->container = self::newContainer();
    }

    private static function newContainer(): Container {
        $container = new Container();
        $container->instance<EventMutex>(new FakeEventMutex());
        $container->instance<SchedulingMutex>(new FakeSchedulingMutex());
        return $container;
    }

    private static function jobToTestWithSchedule(): QueuedCommand {
        return new QueuedCommand(shape(
            'name' => 'JobToTestWithSchedule',
            'payload' => '',
        ));
    }

    <<DataProvider('jobHonoursDisplayNameIfMethodExistsProvider')>>
    public function testJobHonoursDisplayNameIfMethodExists(
        BusCommand<mixed> $job,
        string $jobName,
    ): void {
        $schedule = new Schedule(null, $this->container);
        $scheduledJob = $schedule->job($job);
        self::assertSame($jobName, $scheduledJob->description);
    }

    public function jobHonoursDisplayNameIfMethodExistsProvider(
    ): vec<(BusCommand<mixed>, string)> {
        return vec[
            tuple(self::jobToTestWithSchedule(), 'JobToTestWithSchedule'),
            tuple(
                new QueuedCommand(shape(
                    'name' => 'testJob-123',
                    'payload' => '',
                )),
                'testJob-123',
            ),
            tuple(async () ==> null, 'Closure'),
        ];
    }

    public function testItCanFilterEventsByEnvironments(): void {
        $schedule = new Schedule(null, $this->container);
        $schedule->job(self::jobToTestWithSchedule())
            ->environments('production')
            ->daily();
        $schedule->command('inspire')
            ->environments(vec['staging', 'production'])
            ->everyMinute();
        $schedule->command('foobar', dict['a' => 'b'])
            ->environments(vec['local', 'uat'])
            ->everyMinute();
        $schedule->command('foobar')->hourly();

        $filteredEvents =
            $schedule->eventsForEnvironments(vec['production', 'staging']);

        self::assertCount(3, $filteredEvents);

        self::assertSame(
            'JobToTestWithSchedule',
            $filteredEvents[0]->description,
        );
        self::assertSame(vec['production'], $filteredEvents[0]->environments);
        self::assertSame('0 0 * * *', $filteredEvents[0]->expression);

        self::assertTrue(Regex\matches(
            $filteredEvents[1]->command ?? '',
            re"/artisan.*inspire$/",
        ));
        self::assertSame(
            vec['staging', 'production'],
            $filteredEvents[1]->environments,
        );
        self::assertSame('* * * * *', $filteredEvents[1]->expression);

        self::assertTrue(Regex\matches(
            $filteredEvents[2]->command ?? '',
            re"/artisan.*foobar$/",
        ));
        self::assertSame(vec[], $filteredEvents[2]->environments);
        self::assertSame('0 * * * *', $filteredEvents[2]->expression);
    }

    public function testItCanAddAttributesToEvents(): void {
        $schedule = new Schedule(null, $this->container);

        $event = $schedule->command('inspire')
            ->withAttributes(dict['team' => 'platform'])
            ->withAttributes(dict['labels' => vec['maintenance']]);

        self::assertSame(
            dict[
                'team' => 'platform',
                'labels' => vec['maintenance'],
            ],
            $event->attributes,
        );
    }

    public function testItCanAddAttributesToPendingEvents(): void {
        $schedule = new Schedule(null, $this->container);

        $schedule->withAttributes(dict['team' => 'platform'])
            ->command('inspire');
        $schedule->command('queue:work');

        $events = $schedule->events();

        self::assertSame(dict['team' => 'platform'], $events[0]->attributes);
        self::assertSame(dict[], $events[1]->attributes);
    }

    public function testEventsDoNotRunOnOneServerByDefault(): void {
        $schedule = new Schedule(null, $this->container);

        $schedule->command('inspire')->everyMinute();

        self::assertFalse($schedule->events()[0]->onOneServer);
    }

    public function testEveryEventMayRunOnOneServer(): void {
        Schedule::alwaysOnOneServer();

        try {
            $schedule = new Schedule(null, $this->container);

            $schedule->command('inspire')->everyMinute();
            $schedule->job(self::jobToTestWithSchedule())->daily();
            $schedule->call(async () ==> null)->name('prune')->hourly();
            $schedule->call(async () ==> null)->hourly();

            list($command, $job, $closure, $unnamedClosure) =
                $schedule->events();

            self::assertTrue($command->onOneServer);
            self::assertTrue($job->onOneServer);
            self::assertTrue($closure->onOneServer);
            self::assertFalse($unnamedClosure->onOneServer);
        } finally {
            Schedule::alwaysOnOneServer(false);
        }
    }

    public async function testWhenTaskRunsLongerThan(): Awaitable<void> {
        $schedule = new Schedule(null, $this->container);
        $events = $schedule->eventDispatcher();
        $task = $schedule->command('inspire');

        $called = new Ref(false);

        $schedule->whenTaskRunsLongerThan(5, async ($_task, $_runtime) ==> {
            $called->value = true;
        });

        await $events->dispatch(new ScheduledTaskFinished($task, 1.0));

        self::assertFalse($called->value);

        await $events->dispatch(new ScheduledTaskFinished($task, 10.0));

        self::assertTrue($called->value);
    }

    public async function testWhenTaskRunsLongerThanHandlesFailedTasks(
    ): Awaitable<void> {
        $schedule = new Schedule(null, $this->container);
        $events = $schedule->eventDispatcher();
        $task = $schedule->command('inspire');

        $called = new Ref(false);

        $schedule->whenTaskRunsLongerThan(5, async ($_task, $_runtime) ==> {
            $called->value = true;
        });

        await $events->dispatch(
            new ScheduledTaskFailed($task, new \RuntimeException()),
        );

        self::assertFalse($called->value);

        await $events->dispatch(
            new ScheduledTaskFailed($task, new \RuntimeException(), 10.0),
        );

        self::assertTrue($called->value);
    }
}

<<__EntryPoint>>
async function laravel_console_scheduling_schedule_test(): Awaitable<void> {
    await (new ScheduleTest())->run();
}
