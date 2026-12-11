namespace Illuminate\Contracts\Bus;

case type Command<T> = (function(): Awaitable<T>) | \Hacklar\QueuedCommand;
type DispatchResult<T> = shape(
    ?'result' => T,
    ?'job_id' => string,
);

/**
 * Laravel's bus dispatcher contract. Commands are closures or queued bus
 * commands whose registered job handler runs them, so Laravel's
 * command-class-to-handler map (map, hasCommandHandler, getCommandHandler)
 * is not ported.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Preserve the Laravel bus contract. */
interface Dispatcher {
    public function dispatch<T>(
        Command<T> $command,
    ): Awaitable<DispatchResult<T>>;

    public function dispatchSync<T>(
        Command<T> $command,
        ?\Hacklar\Transaction $transaction = null,
    ): Awaitable<?T>;

    public function dispatchNow<T>(
        (function(): Awaitable<T>) $command,
    ): Awaitable<T>;

    public function dispatchAfterResponse<T>(
        Command<T> $command,
    ): Awaitable<void>;

    // Create a new chain of queueable jobs.
    public function chain(
        vec<\Illuminate\Bus\Chainable> $jobs = vec[],
    ): \Illuminate\Foundation\Bus\PendingChain;

    // Set the pipes commands run in process are sent through.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function pipeThrough(vec<\HackCompat\Bus\CommandPipe> $pipes): this;
}
