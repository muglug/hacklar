namespace Illuminate\Console\Scheduling;

use namespace HH\Lib\Vec;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\Events\ScheduledBackgroundTaskFinished;
use type Illuminate\Container\Container;

/**
 * Laravel's hidden schedule:finish command, which a background event's
 * shell wrapper calls with the event's mutex name and exit code to run
 * its after callbacks and release its mutex.
 */
final class ScheduleFinishCommand extends \Illuminate\Console\Command {
    public function __construct(
        protected Schedule $schedule,
        protected Container $container,
    ) {
        $this->setHidden();
    }

    public function register(Artisan $artisan): void {
        $artisan->interactive('schedule:finish ID [CODE]', 1, 2, (
            $args,
            $io,
        ) ==> {
            $this->setOutput($io);
            return $this->handle($args[0], (int)($args[1] ?? '0'));
        });
    }

    public async function handle(string $id, int $code = 0): Awaitable<void> {
        $events = Vec\filter(
            $this->schedule->events(),
            $event ==> $event->mutexName() === $id,
        );
        foreach ($events as $event) {
            await $event->finish($this->container, $code);
            await $this->schedule
                ->eventDispatcher()
                ->dispatch(new ScheduledBackgroundTaskFinished($event));
        }
    }
}
