namespace Hacklar\Test\Laravel\Integration\Queue;

use namespace HH\Lib\{C, Str};
use type HH\Lib\Ref;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\{
    QueueManager,
    WorkerEvent,
    WorkerOptions,
    WorkerStopReason,
};
use type Illuminate\Queue\Console\WorkCommand;
use type Illuminate\Queue\Events\{
    JobFailed,
    JobProcessed,
    JobProcessing,
    WorkerQueuePaused,
    WorkerStopping,
};
use type Hacklar\Test\Laravel\Queue\QueueCommandFixture;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Queue/WorkCommandTest.php.
 *
 * The command hands the connection, queues and worker options to a
 * runner, which runs the application's Worker; here the runner records
 * what it was given and raises the worker events a real worker would, on
 * the dispatcher the command writes its output from. Events carry a
 * delivery rather than a Job, so the cases check the job name and status
 * the command writes.
 *
 * Left out: the timezone cases (the command writes the process's local
 * time, with no queue.output_timezone config), the sticky-connection
 * cases (no sticky database connections), testMemoryExceeded,
 * testMaxTimeExceeded's timing and the restart and pause checks (the
 * worker's own, which QueueWorkerTest covers), and
 * testReleasedJobIsWrittenAsReleased (a processed delivery does not say
 * whether the job released itself).
 *
 * Left out by name:
 * - Timezone output (the command writes the process's local time, with no
 *   queue.output_timezone config):
 *   testRunTimestampOutputWithDefaultAppTimezone,
 *   testRunTimestampOutputWithDifferentLogTimezone,
 *   testRunTimestampOutputWithSameAppDefaultAndQueueLogDefault.
 * - Sticky database connections are not ported:
 *   testWorkerDoesNotFlushStickyConnectionsByDefault,
 *   testWorkerCanFlushStickyConnections.
 * - The restart and pause checks are the worker's own, covered by
 *   QueueWorkerTest: testDisableLastRestartCheck,
 *   testDisablePauseQueueCheck.
 */
final class WorkCommandTest extends TestCase {
    <<__Override>>
    protected function setUp(): void {
        WorkCommand::flushState();
    }

    public async function testRunningOneJob(): Awaitable<void> {
        $runs = new Ref<vec<(string, vec<string>, WorkerOptions)>>(vec[]);
        $events = new Dispatcher<WorkerEvent>();
        list($exitCode, $output) = await self::work(
            $events,
            async ($connection, $queues, $options) ==> {
                $runs->value[] = tuple($connection, $queues, $options);
                $job = self::delivery('first');
                await $events->dispatch(new JobProcessing($connection, $job));
                await $events->dispatch(new JobProcessed($connection, $job));
                return 0;
            },
            vec['queue:work', '--once'],
        );

        self::assertSame(0, $exitCode);
        self::assertCount(1, $runs->value);
        list($connection, $queues, $options) = $runs->value[0];
        self::assertSame('database', $connection);
        self::assertSame(vec['default'], $queues);
        self::assertTrue($options->once);
        self::assertStringContainsString('first', $output);
        self::assertStringContainsString('RUNNING', $output);
        self::assertStringContainsString('DONE', $output);
    }

    public async function testDaemon(): Awaitable<void> {
        $runs = new Ref<vec<WorkerOptions>>(vec[]);
        list($_exitCode, $_output) = await self::work(
            new Dispatcher<WorkerEvent>(),
            async ($_connection, $_queues, $options) ==> {
                $runs->value[] = $options;
                return 0;
            },
            vec['queue:work', '--queue=high,low,high', '--stop-when-empty'],
        );

        self::assertFalse($runs->value[0]->once);
        self::assertTrue($runs->value[0]->stopWhenEmpty);
    }

    public async function testGetQueueJoinsTheQueues(): Awaitable<void> {
        $queues = new Ref<vec<string>>(vec[]);
        await self::work(
            new Dispatcher<WorkerEvent>(),
            async ($_connection, $names, $_options) ==> {
                $queues->value = $names;
                return 0;
            },
            vec['queue:work', '--queue=high,low,high'],
        );

        self::assertSame(vec['high', 'low'], $queues->value);
    }

    public async function testMaxJobsExceeded(): Awaitable<void> {
        $runs = new Ref<vec<WorkerOptions>>(vec[]);
        await self::work(
            new Dispatcher<WorkerEvent>(),
            async ($_connection, $_queues, $options) ==> {
                $runs->value[] = $options;
                return 0;
            },
            vec['queue:work', '--max-jobs=1', '--max-time=1'],
        );

        self::assertSame(1, $runs->value[0]->maxJobs);
        self::assertSame(1, $runs->value[0]->maxTime);
    }

    public async function testMemoryExitCode(): Awaitable<void> {
        list($exitCode, $_output) = await self::work(
            new Dispatcher<WorkerEvent>(),
            async ($_connection, $_queues, $_options) ==> 25,
            vec['queue:work', '--once'],
        );

        self::assertSame(25, $exitCode);
    }

    public async function testFailedJobListenerOnlyRunsOnce(): Awaitable<void> {
        $events = new Dispatcher<WorkerEvent>();
        $runner = async (
            string $connection,
            vec<string> $_queues,
            WorkerOptions $_options,
        ) ==> {
            await $events->dispatch(new JobFailed(
                $connection,
                self::delivery('failing'),
                new \RuntimeException('Whoops'),
            ));
            return 0;
        };
        list($_exitCode, $first) =
            await self::work($events, $runner, vec['queue:work', '--once']);
        list($_exitCode, $second) =
            await self::work($events, $runner, vec['queue:work', '--once']);

        self::assertSame(1, C\count(Str\split($first, "FAIL")) - 1);
        // The listener stays on the first command, as Laravel registers
        // it once per process.
        self::assertSame(0, C\count(Str\split($second, "FAIL")) - 1);
    }

    public async function testManuallyFailedJobIsOnlyWrittenAsFailed(
    ): Awaitable<void> {
        $events = new Dispatcher<WorkerEvent>();
        list($_exitCode, $output) = await self::work(
            $events,
            async ($connection, $_queues, $_options) ==> {
                $job = self::delivery('failing');
                await $events->dispatch(new JobProcessing($connection, $job));
                await $events->dispatch(new JobFailed(
                    $connection,
                    $job,
                    new \RuntimeException('Whoops'),
                ));
                return 0;
            },
            vec['queue:work', '--once'],
        );

        self::assertStringContainsString('FAIL', $output);
        self::assertStringNotContainsString('DONE', $output);
    }

    public async function testStopReasonIsWritten(): Awaitable<void> {
        $events = new Dispatcher<WorkerEvent>();
        list($_exitCode, $output) = await self::work(
            $events,
            async ($connection, $_queues, $_options) ==> {
                await $events->dispatch(self::stopping($connection));
                return 0;
            },
            vec['queue:work', '--max-jobs=1'],
        );

        self::assertStringContainsString(
            'Worker STOPPED Maximum jobs exceeded',
            $output,
        );
    }

    public async function testStopReasonIsWrittenAsJson(): Awaitable<void> {
        $events = new Dispatcher<WorkerEvent>();
        list($_exitCode, $output) = await self::work(
            $events,
            async ($connection, $_queues, $_options) ==> {
                await $events->dispatch(self::stopping($connection));
                return 0;
            },
            vec['queue:work', '--max-jobs=1', '--json'],
        );

        $log = self::lastJson($output);
        self::assertSame('info', $log['level'] ?? null);
        self::assertSame('stopped', $log['status'] ?? null);
        self::assertSame('max_jobs', $log['reason'] ?? null);
        self::assertSame(0, $log['exit_code'] ?? null);
        self::assertSame(1, $log['jobs_processed'] ?? null);
    }

    public async function testPausedQueueStatusIsWrittenAsJson(
    ): Awaitable<void> {
        $events = new Dispatcher<WorkerEvent>();
        list($_exitCode, $output) = await self::work(
            $events,
            async ($connection, $_queues, $_options) ==> {
                await $events->dispatch(
                    new WorkerQueuePaused($connection, 'default'),
                );
                return 0;
            },
            vec['queue:work', '--once', '--json'],
        );

        $log = self::lastJson($output);
        self::assertSame('warning', $log['level'] ?? null);
        self::assertSame('database', $log['connection'] ?? null);
        self::assertSame('default', $log['queue'] ?? null);
        self::assertSame('paused', $log['status'] ?? null);
    }

    public async function testJobOutputIsWrittenAsJson(): Awaitable<void> {
        $events = new Dispatcher<WorkerEvent>();
        list($_exitCode, $output) = await self::work(
            $events,
            async ($connection, $_queues, $_options) ==> {
                $job = self::delivery('first');
                await $events->dispatch(new JobProcessing($connection, $job));
                await $events->dispatch(new JobProcessed($connection, $job));
                return 0;
            },
            vec['queue:work', '--once', '--json'],
        );

        $log = self::lastJson($output);
        self::assertSame('success', $log['status'] ?? null);
        self::assertSame('first', $log['job'] ?? null);
        self::assertSame('job-id', $log['id'] ?? null);
        self::assertTrue(C\contains_key($log, 'duration'));
    }

    public async function testJobsAreNotWorkedInMaintenanceModeWithOnce(
    ): Awaitable<void> {
        $runs = new Ref(0);
        $artisanRun = await QueueCommandFixture::run(
            $artisan ==> (
                new WorkCommand(
                    new QueueManager(),
                    async ($_connection, $_queues, $_options) ==> {
                        $runs->value++;
                        return 0;
                    },
                    null,
                    () ==> true,
                )
            )->register($artisan),
            vec['queue:work', '--once', '--sleep=0'],
        );

        self::assertSame(0, $artisanRun[0]);
        self::assertSame(0, $runs->value);
    }

    private static function work(
        Dispatcher<WorkerEvent> $events,
        (function(string, vec<string>, WorkerOptions): Awaitable<int>) $runner,
        vec<string> $arguments,
    ): Awaitable<(int, string)> {
        return QueueCommandFixture::run(
            $artisan ==> (new WorkCommand(new QueueManager(), $runner, $events))
                ->register($artisan),
            $arguments,
        );
    }

    private static function delivery(string $name): \Hacklar\JobDelivery {
        return shape(
            'id' => 'job-id',
            'name' => $name,
            'queue' => 'default',
            'attempts' => 1,
        );
    }

    private static function stopping(string $connection): WorkerStopping {
        return new WorkerStopping(
            0,
            null,
            WorkerStopReason::MaxJobsExceeded,
            1,
            null,
            12.0,
            $connection,
            'default',
        );
    }

    private static function lastJson(string $output): dict<arraykey, mixed> {
        $lines = Str\split(Str\trim($output), "\n");
        $decoded =
            \json_decode(C\lastx($lines), true, 512, \JSON_FB_HACK_ARRAYS);
        return $decoded is dict<_, _> ? dict($decoded) : dict[];
    }
}

<<__EntryPoint>>
async function laravel_integration_work_command_test(): Awaitable<void> {
    await (new WorkCommandTest())->run();
}
