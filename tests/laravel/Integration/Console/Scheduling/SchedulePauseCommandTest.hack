namespace Hacklar\Test\Laravel\Integration\Console\Scheduling;

use namespace HH\Lib\{C, IO};
use type Illuminate\Console\ManuallyFailedException;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Cache\{ArrayStore, Repository};
use type Illuminate\Console\OutputStyle;
use type Illuminate\Console\Events\SchedulePaused;
use type Illuminate\Console\Scheduling\{
    Schedule,
    SchedulePauseCommand,
    SchedulingEvent,
};
use type Illuminate\Events\Dispatcher;

/**
 * Port of laravel/framework tests/Integration/Console/Scheduling/SchedulePauseCommandTest.php.
 *
 * The command is built over an array cache and a typed scheduling event
 * dispatcher, whose dispatched events a listener records where Laravel
 * fakes the Event facade. artisan('schedule:pause') is the command's
 * handle(); a failed command throws ManuallyFailedException.
 */
final class SchedulePauseCommandTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Schedule::$pausable = true;
    }

    public async function testDispatchesEvent(): Awaitable<void> {
        list($command, $events) = self::command();

        await $command->handle();

        self::assertTrue(C\any($events->value, $e ==> $e is SchedulePaused));
    }

    public async function testFailsWhenPausingIsDisabled(): Awaitable<void> {
        list($command, $events) = self::command();
        Schedule::$pausable = false;

        await self::assertThrowsAsync(
            ManuallyFailedException::class,
            () ==> $command->handle(),
        );
        self::assertFalse(C\any($events->value, $e ==> $e is SchedulePaused));
    }

    private static function command(
    ): (SchedulePauseCommand, Ref<vec<SchedulingEvent>>) {
        $events = new Ref(vec[]);
        $dispatcher = new Dispatcher<SchedulingEvent>();
        $dispatcher->listen(async $event ==> {
            $events->value[] = $event;
            return null;
        });
        $command = new SchedulePauseCommand(
            new Repository(new ArrayStore()),
            $dispatcher,
        );
        $command->setOutput(OutputStyle::scripted(
            new IO\MemoryHandle(),
            new IO\MemoryHandle(),
            new IO\MemoryHandle(),
            false,
        ));
        return tuple($command, $events);
    }
}

<<__EntryPoint>>
async function laravel_integration_console_scheduling_schedule_pause_command_test(
): Awaitable<void> {
    await (new SchedulePauseCommandTest())->run();
}
