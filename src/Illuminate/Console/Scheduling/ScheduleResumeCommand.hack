namespace Illuminate\Console\Scheduling;

use type Illuminate\Cache\Repository as Cache;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\Events\ScheduleResumed;
use type Illuminate\Events\Dispatcher;

// Laravel's schedule:resume command, also registered as schedule:continue.
final class ScheduleResumeCommand extends \Illuminate\Console\Command {
    public function __construct(
        protected Cache $cache,
        protected Dispatcher<SchedulingEvent> $dispatcher,
    ) {}

    public function register(Artisan $artisan): void {
        foreach (vec['schedule:resume', 'schedule:continue'] as $name)
            $artisan->interactive($name, 0, 0, ($_args, $io) ==> {
                $this->setOutput($io);
                return $this->handle();
            });
    }

    public async function handle(): Awaitable<void> {
        await $this->cache->forget('illuminate:schedule:paused');
        await $this->dispatcher->dispatch(new ScheduleResumed());
        await $this->info('   INFO  Scheduled task processing has resumed.');
    }
}
