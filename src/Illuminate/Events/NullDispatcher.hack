namespace Illuminate\Events;

/**
 * Laravel's NullDispatcher: wraps a dispatcher, drops dispatched, pushed
 * and halting events, and forwards listener registration and the other
 * calls to the wrapped dispatcher. Laravel forwards the remaining calls
 * through __call; here each public method is overridden.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class NullDispatcher<T> extends Dispatcher<T> {
    public function __construct(private Dispatcher<T> $dispatcher) {}

    <<__Override>>
    public async function dispatch(
        T $_event,
        ?\Hacklar\Transaction $_tx = null,
    ): Awaitable<?vec<mixed>> {
        return null;
    }

    <<__Override>>
    public function push(T $_event): void {}

    <<__Override>>
    public async function until(
        T $_event,
        ?\Hacklar\Transaction $_tx = null,
    ): Awaitable<mixed> {
        return null;
    }

    <<__Override>>
    public async function dispatchSafely(
        T $_event,
        (function(\Throwable): void) $_report,
    ): Awaitable<void> {}

    <<__Override>>
    public function listen(EventCallback<T> ...$listeners): void {
        $this->dispatcher->listen(...$listeners);
    }

    <<__Override>>
    public function hasListeners(): bool {
        return $this->dispatcher->hasListeners();
    }

    <<__Override>>
    public function subscribe(
        (function(Dispatcher<T>): vec<EventCallback<T>>) $subscriber,
    ): void {
        $this->dispatcher->subscribe($subscriber);
    }

    <<__Override>>
    public async function flush(): Awaitable<void> {
        await $this->dispatcher->flush();
    }

    <<__Override>>
    public function forget(): void {
        $this->dispatcher->forget();
    }

    <<__Override>>
    public function forgetPushed(): void {
        $this->dispatcher->forgetPushed();
    }

    <<__Override>>
    public function onBroadcast(
        (function(T, ?\Hacklar\Transaction): Awaitable<void>) $broadcast,
    ): void {
        $this->dispatcher->onBroadcast($broadcast);
    }

    <<__Override>>
    public function listenAtDispatch(
        (function(T, ?\Hacklar\Transaction): Awaitable<void>) $listener,
    ): void {
        $this->dispatcher->listenAtDispatch($listener);
    }

    <<__Override>>
    public function listenAfterCommit(
        (function(T): Awaitable<void>) $listener,
    ): void {
        $this->dispatcher->listenAfterCommit($listener);
    }

    <<__Override>>
    public function listenQueued(
        \Hacklar\JobQueue $jobs,
        string $name,
        (function(T): string) $encode,
        (function(string): T) $decode,
        (function(T): Awaitable<void>) $listener,
        int $delay = 0,
        \Hacklar\QueuedListenerOptions<T> $options = shape(),
    ): void {
        $this->dispatcher->listenQueued(
            $jobs,
            $name,
            $encode,
            $decode,
            $listener,
            $delay,
            $options,
        );
    }

    <<__Override>>
    public function getListeners(): vec<EventListener<T>> {
        return $this->dispatcher->getListeners();
    }

    <<__Override>>
    public function getRawListeners(): vec<EventListener<T>> {
        return $this->dispatcher->getRawListeners();
    }

    <<__Override>>
    public async function defer<TResult>(
        (function(): Awaitable<TResult>) $callback,
        ?keyset<string> $events = null,
    ): Awaitable<TResult> {
        return await $this->dispatcher->defer($callback, $events);
    }

    // Laravel's forwardDecoratedCallTo returns the decorator when the
    // wrapped dispatcher returns itself.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    <<__Override>>
    public function setTransactionManagerResolver(
        (function(): ?\Hacklar\Transaction) $resolver,
    ): this {
        $this->dispatcher->setTransactionManagerResolver($resolver);
        return $this;
    }
}
