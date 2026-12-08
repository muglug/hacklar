namespace Illuminate\Console\Scheduling;

use type Illuminate\Contracts\Cache\Repository as Cache;
use type Illuminate\Console\Application as Artisan;

/**
 * Laravel's schedule:interrupt command: stores the current time, in
 * milliseconds, as the interrupt signal running schedule:run commands
 * poll. A frozen Hacklar\Clock supplies the time in tests.
 */
final class ScheduleInterruptCommand extends \Illuminate\Console\Command {
    public function __construct(
        protected Cache $cache,
        protected ?\Hacklar\Clock $clock = null,
    ) {}

    public function register(Artisan $artisan): void {
        $artisan->interactive('schedule:interrupt', 0, 0, ($_args, $io) ==> {
            $this->setOutput($io);
            return $this->handle();
        });
    }

    public async function handle(): Awaitable<void> {
        if (!Schedule::$interruptible)
            $this->fail('Schedule interrupting is currently disabled.');
        $microseconds = $this->clock?->microseconds() ??
            \Hacklar\Clock::systemMicroseconds();
        await $this->cache->forever(
            'illuminate:schedule:interrupt',
            \HH\Lib\Math\int_div($microseconds, 1000),
        );
        await $this->info('   INFO  Broadcasting schedule interrupt signal.');
    }
}
