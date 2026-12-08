namespace Illuminate\Foundation\Bus;

use type Illuminate\Contracts\Bus\{Command, DispatchResult};
use type Illuminate\Support\Facades\Bus;

/**
 * Laravel's DispatchesJobs trait for controllers: dispatch() and
 * dispatchSync() send a bus command through the Bus facade, as Laravel's
 * dispatch() and dispatch_sync() helpers do.
 */
/* HAKANA_IGNORE[UnusedTrait] Laravel API. */
trait DispatchesJobs {
    // Dispatch a job to its appropriate handler.
    protected function dispatch<T>(
        Command<T> $job,
    ): Awaitable<DispatchResult<T>> {
        return Bus::dispatch<T>($job);
    }

    // Dispatch a job to its appropriate handler in the current process.
    public function dispatchSync<T>(Command<T> $job): Awaitable<?T> {
        return Bus::dispatchSync<T>($job);
    }
}
