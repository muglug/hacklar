namespace Illuminate\Console\Scheduling;

use type Illuminate\Console\Application as Artisan;

// Laravel's schedule:clear-cache command: clears every held overlap mutex.
final class ScheduleClearCacheCommand extends \Illuminate\Console\Command {
    public function __construct(protected Schedule $schedule) {}

    public function register(Artisan $artisan): void {
        $artisan->interactive('schedule:clear-cache', 0, 0, ($_args, $io) ==> {
            $this->setOutput($io);
            return $this->handle();
        });
    }

    public async function handle(): Awaitable<void> {
        $mutexCleared = false;
        foreach ($this->schedule->events() as $event) {
            if (await $event->mutex->exists($event)) {
                await $this->info(
                    '   INFO  Deleting mutex for ['.($event->command ?? '').']',
                );
                await $event->mutex->forget($event);
                $mutexCleared = true;
            }
        }
        if (!$mutexCleared)
            await $this->info('   INFO  No mutex files were found.');
    }
}
