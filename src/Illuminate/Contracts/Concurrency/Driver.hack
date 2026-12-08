namespace Illuminate\Contracts\Concurrency;

use type Illuminate\Support\Defer\{
    DeferredCallback,
    DeferredCallbackCollection,
};

// One unit of concurrent work.
type ConcurrencyTask = (function(): Awaitable<mixed>);

/**
 * Laravel's concurrency Driver contract.
 *
 * Laravel takes a Closure or an array of them and returns their results
 * in the same keys. Hack takes a dict of async tasks (a list becomes keys
 * 0..n), and the timeout is whole seconds rather than a CarbonInterval.
 * defer() pushes onto the request's DeferredCallbackCollection, passed
 * explicitly because there is no global defer() helper.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract; applications supply their own implementations. */
interface Driver {
    public function run(
        dict<arraykey, ConcurrencyTask> $tasks,
        ?int $timeout = null,
    ): Awaitable<dict<arraykey, mixed>>;

    public function defer(
        dict<arraykey, ConcurrencyTask> $tasks,
        DeferredCallbackCollection $deferred,
    ): DeferredCallback;
}
