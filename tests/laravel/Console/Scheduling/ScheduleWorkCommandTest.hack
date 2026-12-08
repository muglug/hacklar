namespace Hacklar\Test\Laravel\Console\Scheduling;

use type Hacklar\Clock;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\IO\MemoryHandle;
use type Illuminate\Console\OutputStyle;
use type Illuminate\Process\{Factory, FakeInvokedProcess};

/**
 * Port of laravel/framework tests/Console/Scheduling/ScheduleWorkCommandTest.php.
 *
 * A frozen Hacklar\Clock given to the command stands in for
 * Carbon::setTestNow. The worker traps signals with pcntl_signal, as
 * Laravel's Signals registry is not ported, so the stop-signal case sends
 * the process a real SIGTERM and dispatches it. The Process double is a
 * FakeInvokedProcess that reports running once and then finishes. Nothing
 * is left out.
 */
final class ScheduleWorkCommandTest extends TestCase {
    // 2026-06-27 12:00:30 UTC.
    const int NOW = 1782561630;

    public function test_stop_signal_marks_the_worker_to_quit(): void {
        try {
            $command = new ScheduleWorkCommandTestStub(
                null,
                new Clock('UTC', self::NOW),
            );

            $command->callListenForSignals();

            self::assertFalse($command->shouldQuit());

            \posix_kill(\posix_getpid(), \SIGTERM);
            \pcntl_signal_dispatch();

            self::assertTrue($command->shouldQuit());
        } finally {
            \pcntl_signal(\SIGINT, \SIG_DFL);
            \pcntl_signal(\SIGTERM, \SIG_DFL);
        }
    }

    public async function test_in_flight_executions_finish_before_the_worker_quits(
    ): Awaitable<void> {
        $execution = new FakeInvokedProcess(
            'schedule:run',
            (new Factory())->describe()
                ->output('scheduled task ran')
                ->iterations(1),
        );

        $command =
            new ScheduleWorkCommandTestStub(null, new Clock('UTC', self::NOW));
        $buffer = new MemoryHandle();
        $command->setOutput(OutputStyle::scripted(
            new MemoryHandle(),
            $buffer,
            new MemoryHandle(),
            false,
        ));

        // Simulate the stop signal arriving while a "schedule:run" execution
        // is still in progress (after the worker's very first loop tick).
        $command->onTick = (ScheduleWorkCommandTestStub $command) ==> {
            if ($command->ticks === 1) {
                $command->markShouldQuit();
            }
        };

        $status = await $command->runWork('schedule:run', vec[$execution]);

        self::assertSame(0, $status);
        self::assertSame(vec[], $command->remainingExecutions());
        self::assertStringContainsString(
            'scheduled task ran',
            $buffer->getBuffer(),
        );
    }

    public async function test_no_new_executions_are_started_after_a_stop_signal(
    ): Awaitable<void> {
        // A new run would normally be started on the zero second of the
        // minute.
        $command = new ScheduleWorkCommandTestStub(
            null,
            new Clock('UTC', self::NOW - 30),
        );
        $command->markShouldQuit();

        // With no executions in flight and a stop signal already received,
        // the worker must exit immediately without starting a new
        // "schedule:run".
        $status = await $command->runWork('schedule:run');

        self::assertSame(0, $status);
        self::assertSame(vec[], $command->remainingExecutions());
        self::assertSame(1, $command->ticks);
    }
}

<<__EntryPoint>>
async function laravel_console_scheduling_schedule_work_command_test(
): Awaitable<void> {
    await (new ScheduleWorkCommandTest())->run();
}
