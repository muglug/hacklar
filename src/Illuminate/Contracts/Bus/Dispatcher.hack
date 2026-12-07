namespace Illuminate\Contracts\Bus;

case type Command<T> = (function(): Awaitable<T>) | \Hacklar\QueuedCommand;
type DispatchResult<T> = shape(
    ?'result' => T,
    ?'job_id' => string,
);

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
}
