namespace Hacklar\Test\Laravel\Integration\Console\Scheduling;

use namespace HH\Lib\{C, IO};
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Cache\{ArrayStore, Repository};
use type Illuminate\Console\OutputStyle;
use type Illuminate\Console\Events\ScheduleResumed;
use type Illuminate\Console\Scheduling\{ScheduleResumeCommand, SchedulingEvent};
use type Illuminate\Events\Dispatcher;

/**
 * Port of laravel/framework tests/Integration/Console/Scheduling/ScheduleResumeCommandTest.php.
 *
 * The command is built over an array cache and a typed scheduling event
 * dispatcher, whose dispatched events a listener records where Laravel
 * fakes the Event facade. artisan('schedule:resume') is the command's
 * handle().
 */
final class ScheduleResumeCommandTest extends TestCase {
    public async function testDispatchesEvent(): Awaitable<void> {
        $events = new Ref(vec[]);
        $dispatcher = new Dispatcher<SchedulingEvent>();
        $dispatcher->listen(async $event ==> {
            $events->value[] = $event;
            return null;
        });
        $command = new ScheduleResumeCommand(
            new Repository(new ArrayStore()),
            $dispatcher,
        );
        $command->setOutput(OutputStyle::scripted(
            new IO\MemoryHandle(),
            new IO\MemoryHandle(),
            new IO\MemoryHandle(),
            false,
        ));

        await $command->handle();

        self::assertTrue(C\any($events->value, $e ==> $e is ScheduleResumed));
    }
}

<<__EntryPoint>>
async function laravel_integration_console_scheduling_schedule_resume_command_test(
): Awaitable<void> {
    await (new ScheduleResumeCommandTest())->run();
}
