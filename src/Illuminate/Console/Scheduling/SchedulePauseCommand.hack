namespace Illuminate\Console\Scheduling;

use type Illuminate\Cache\Repository as Cache;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\Events\SchedulePaused;
use type Illuminate\Events\Dispatcher;

// Laravel's schedule:pause command.
final class SchedulePauseCommand extends \Illuminate\Console\Command {
    public function __construct(
        protected Cache $cache,
        protected Dispatcher<SchedulingEvent> $dispatcher,
    ) {}

    public function register(Artisan $artisan): void {
        $artisan->interactive('schedule:pause', 0, 0, ($_args, $io) ==> {
            $this->setOutput($io);
            return $this->handle();
        });
    }

    public async function handle(): Awaitable<void> {
        if (!Schedule::$pausable)
            $this->fail('Schedule pausing is currently disabled.');
        await $this->cache->forever('illuminate:schedule:paused', true);
        await $this->dispatcher->dispatch(new SchedulePaused());
        await $this->info(
            '   INFO  Scheduled task processing has been paused.',
        );
    }
}
