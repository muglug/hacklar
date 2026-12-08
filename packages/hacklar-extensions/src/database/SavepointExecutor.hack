namespace Hacklar;

interface SavepointExecutor extends Executor {
    public function withSavepointIfNeeded<T>(
        (function(): Awaitable<T>) $work,
    ): Awaitable<T>;
}
