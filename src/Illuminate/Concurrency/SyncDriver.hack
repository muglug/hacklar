namespace Illuminate\Concurrency;

use type Illuminate\Contracts\Concurrency\{ConcurrencyTask, Driver};
use type Illuminate\Support\Defer\{
    DeferredCallback,
    DeferredCallbackCollection,
};

/**
 * Laravel's SyncDriver: runs each task in turn, in the current process.
 * See Contracts\Concurrency\Driver for the Hack task shape.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's driver is extensible. */
class SyncDriver implements Driver {
    public async function run(
        dict<arraykey, ConcurrencyTask> $tasks,
        ?int $_timeout = null,
    ): Awaitable<dict<arraykey, mixed>> {
        $results = dict[];
        foreach ($tasks as $key => $task) {
            $results[$key] = await $task();
        }
        return $results;
    }

    public function defer(
        dict<arraykey, ConcurrencyTask> $tasks,
        DeferredCallbackCollection $deferred,
    ): DeferredCallback {
        $callback = new DeferredCallback(async () ==> {
            foreach ($tasks as $task) {
                await $task();
            }
        });
        $deferred->once(
            $callback->name,
            async () ==> {
                await $callback->invoke();
            },
        );
        return $callback;
    }
}
