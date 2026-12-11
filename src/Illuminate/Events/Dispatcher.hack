namespace Illuminate\Events;

use namespace HH\Lib\{C, Vec};
use type Hacklar\{DeferredProviderEventContext, EventDecision};

type EventListener<T> = (function(T, ?\Hacklar\Transaction): Awaitable<mixed>);
type EventCallback<T> = (function(T): Awaitable<mixed>);
// A listener given to listen(), or the name given to listenQueued().
case type EventListenerSource<T> = string | EventCallback<T>;
type EventListenerRegistration<T> = shape(
    'position' => int,
    'listener' => EventListener<T>,
    'collectResponse' => bool,
);

<<__Sealed(
    \Illuminate\Support\Testing\Fakes\EventFake::class,
    NullDispatcher::class,
)>>
class Dispatcher<T> implements \Illuminate\Contracts\Events\Dispatcher<T> {
    use \Illuminate\Support\Queue\Concerns\ResolvesQueueRoutes;

    private vec<EventListenerRegistration<T>> $listeners = vec[];
    private vec<EventCallback<T>> $listenerCallbacks = vec[];
    private keyset<string> $queuedListenerNames = keyset[];
    // The container the broadcasting factory is resolved from.
    protected ?\Illuminate\Contracts\Container\Container $container = null;
    private vec<T> $pushed = vec[];
    private vec<(T, ?\Hacklar\Transaction, bool)> $deferredEvents = vec[];
    private bool $deferringEvents = false;
    private ?keyset<string> $eventsToDefer = null;
    private ?(function(): ?\Hacklar\Transaction) $transactionManagerResolver =
        null;

    /**
     * Create a new event dispatcher. As in Laravel, events implementing
     * ShouldBroadcast are queued on the container's broadcasting factory
     * (the given container, else the global instance) before the listeners
     * run, with the dispatch's transaction.
     */
    public function __construct(
        ?\Illuminate\Contracts\Container\Container $container = null,
    ) {
        $this->container = $container;
    }

    /**
     * Laravel's listen($events, $listener). The dispatcher is typed to its
     * event, so only listeners are given, one or several; each response is
     * collected by dispatch().
     */
    public function listen(EventCallback<T> ...$listeners): void {
        foreach ($listeners as $listener) {
            $this->listenerCallbacks[] = $listener;
            $this->addListener($this->makeListener($listener));
        }
    }

    /**
     * Hack-only: whether the listener was given to listen(), or a queued
     * listener of that name to listenQueued(). Laravel's
     * EventFake::assertListening() reads the listener out of the wrapping
     * closure with reflection; here the dispatcher remembers them.
     */
    protected function hasListener(EventListenerSource<T> $listener): bool {
        if ($listener is string)
            return C\contains_key($this->queuedListenerNames, $listener);
        foreach ($this->listenerCallbacks as $callback) {
            /* HAKANA_IGNORE[StrictObjectEquality] A listener matches itself. */
            if ($callback === $listener) return true;
        }
        return false;
    }

    // Laravel's makeListener() resolves a class or closure into a
    // callable; listeners here are closures, which get the dispatch's
    // transaction argument.
    public function makeListener(EventCallback<T> $listener): EventListener<T> {
        return ($event, $_tx) ==> $listener($event);
    }

    /**
     * Laravel subscribers are objects with a subscribe($events) method that
     * either registers listeners or returns them. A Hack subscriber is that
     * method as a function: it receives the dispatcher and returns the
     * listeners to register, in order (an empty vec when it registered them
     * itself).
     */
    public function subscribe(
        (function(Dispatcher<T>): vec<EventCallback<T>>) $subscriber,
    ): void {
        $this->listen(...$subscriber($this));
    }

    public function listenAtDispatch(
        (function(T, ?\Hacklar\Transaction): Awaitable<void>) $listener,
    ): void {
        $this->addListener(async (T $event, ?\Hacklar\Transaction $tx) ==> {
            await $listener($event, $tx);
            return null;
        });
    }
    public function listenAfterCommit(
        (function(T): Awaitable<void>) $listener,
    ): void {
        $this->listenAtDispatch(
            $this->createCallbackForListenerRunningAfterCommits($listener),
        );
    }

    // Runs the listener once the dispatch's transaction (or the resolver's
    // current one) commits, or at once outside a transaction.
    protected function createCallbackForListenerRunningAfterCommits(
        (function(T): Awaitable<void>) $listener,
    ): (function(T, ?\Hacklar\Transaction): Awaitable<void>) {
        return async (T $event, ?\Hacklar\Transaction $tx) ==> {
            $transaction = $tx ?? $this->resolveTransactionManager();
            if ($transaction is null) await $listener($event);
            else $transaction->afterCommit(() ==> $listener($event));
        };
    }
    public function background(
        \Illuminate\Support\Defer\DeferredCallbackCollection $deferred,
        T $event,
        ?\Hacklar\Transaction $tx = null,
    ): void {
        $task = async () ==> {
            await $this->dispatch($event);
        };
        if ($tx is null) $deferred->push($task);
        else
            $tx->afterCommit(async () ==> {
                $deferred->push($task);
            });
    }
    public function listenQueued(
        \Hacklar\JobQueue $jobs,
        string $name,
        (function(T): string) $encode,
        (function(string): T) $decode,
        (function(T): Awaitable<void>) $listener,
        int $delay = 0,
        \Hacklar\QueuedListenerOptions<T> $options = shape(),
    ): void {
        invariant($delay >= 0, 'Invalid listener delay');
        $this->queuedListenerNames[] = $name;
        $job = 'event.'.$name;
        $debounce = $options['debounce'] ?? null;
        invariant(
            $debounce is null || $delay > 0,
            'Debounced listener requires a positive interval',
        );
        $jobs->register(
            $job,
            $bytes ==> $listener($decode($bytes)),
            $options['middleware'] ?? vec[],
        );
        $this->listenAtDispatch(
            $this->createQueuedHandlerCallable(
                $jobs,
                $job,
                $encode,
                $delay,
                $options,
            ),
        );
    }

    // The listener that queues the job for each event its when() accepts.
    protected function createQueuedHandlerCallable(
        \Hacklar\JobQueue $jobs,
        string $job,
        (function(T): string) $encode,
        int $delay,
        \Hacklar\QueuedListenerOptions<T> $options,
    ): (function(T, ?\Hacklar\Transaction): Awaitable<void>) {
        return async (T $event, ?\Hacklar\Transaction $tx) ==> {
            $when = $options['when'] ?? null;
            if ($when is nonnull && !$when($event)) return;
            await $this->queueHandler(
                $jobs,
                $job,
                $event,
                $encode($event),
                $tx,
                $delay,
                $options,
            );
        };
    }

    // Queues the listener's job: debounced, inside the transaction, or
    // pushed at once.
    protected async function queueHandler(
        \Hacklar\JobQueue $jobs,
        string $job,
        T $event,
        string $payload,
        ?\Hacklar\Transaction $tx,
        int $delay,
        \Hacklar\QueuedListenerOptions<T> $options,
    ): Awaitable<void> {
        $debounce = $options['debounce'] ?? null;
        if ($debounce is nonnull) {
            await $jobs->debounce(
                $tx,
                $job,
                $debounce($event),
                $payload,
                $delay,
                $options['max_wait'] ?? null,
            );
            return;
        }
        if ($tx is nonnull)
            await $jobs->enqueue($tx, $job, $payload, \time() + $delay);
        else await $jobs->push($job, $payload, $delay);
    }

    public function afterCommit(\Hacklar\Transaction $tx, T $event): void {
        $tx->afterCommit(async () ==> {
            await $this->dispatch($event);
        });
    }

    /**
     * Calls the listeners and returns their responses, as Laravel does. A
     * listener returning false (or a vetoing EventDecision) stops the
     * remaining listeners. Returns null when the event is deferred or waits
     * for a transaction to commit.
     */
    public async function dispatch(
        T $event,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<?vec<mixed>> {
        list($responses, $_) = await $this->dispatchOrHalt($event, $tx, false);
        return $responses;
    }

    // Returns the first non-null listener response, as Laravel's until().
    public async function until(
        T $event,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<mixed> {
        list($_, $response) = await $this->dispatchOrHalt($event, $tx, true);
        return $response;
    }

    private async function dispatchOrHalt(
        T $event,
        ?\Hacklar\Transaction $tx,
        bool $halt,
    ): Awaitable<(?vec<mixed>, mixed)> {
        if ($this->shouldDeferEvent($event)) {
            $this->deferredEvents[] = tuple($event, $tx, $halt);
            return tuple(null, null);
        }
        // Laravel registers ShouldDispatchAfterCommit events with the
        // transaction manager; the transaction is the given one, or the
        // resolver's current one.
        if ($event is \Illuminate\Contracts\Events\ShouldDispatchAfterCommit) {
            $transaction = $tx ?? $this->resolveTransactionManager();
            if ($transaction is nonnull) {
                $transaction->afterCommit(async () ==> {
                    await $this->invokeListeners($event, null, $halt);
                });
                return tuple(null, null);
            }
        }
        return await $this->invokeListeners($event, $tx, $halt);
    }

    protected async function invokeListeners(
        T $event,
        ?\Hacklar\Transaction $tx,
        bool $halt = false,
    ): Awaitable<(?vec<mixed>, mixed)> {
        if ($this->shouldBroadcast($event))
            await $this->broadcastEvent($event, $tx);
        $responses = vec[];
        foreach ($this->listenersFor($event) as $registration) {
            $listener = $registration['listener'];
            $response = await $listener($event, $tx);
            if ($halt && $response is nonnull) return tuple(null, $response);
            if (
                $response === false ||
                ($response is EventDecision && $response->isVeto())
            )
                break;
            if ($registration['collectResponse']) $responses[] = $response;
        }
        return $halt ? tuple(null, null) : tuple($responses, null);
    }

    // Determine if the payload has a broadcastable event.
    protected function shouldBroadcast(T $event): bool {
        return $event is \Illuminate\Contracts\Broadcasting\ShouldBroadcast &&
            $this->broadcastWhen($event);
    }

    // Check if the event should be broadcasted by the condition.
    protected function broadcastWhen(
        \Illuminate\Contracts\Broadcasting\ShouldBroadcast $event,
    ): bool {
        return $event is \HackCompat\Broadcasting\HasBroadcastCondition
            ? $event->broadcastWhen()
            : true;
    }

    // Broadcast the given event class.
    protected async function broadcastEvent(
        T $event,
        ?\Hacklar\Transaction $tx,
    ): Awaitable<void> {
        if (!($event is \Illuminate\Contracts\Broadcasting\ShouldBroadcast))
            return;
        $container =
            $this->container ?? \Illuminate\Container\Container::getInstance();
        await $container->get<\Illuminate\Contracts\Broadcasting\Factory>()
            ->queue($event, $tx);
    }

    public function hasListeners(): bool {
        return !C\is_empty($this->listeners);
    }

    public function getListeners(): vec<EventListener<T>> {
        return Vec\map($this->listeners, $entry ==> $entry['listener']);
    }

    public function getRawListeners(): vec<EventListener<T>> {
        return Vec\map($this->listeners, $entry ==> $entry['listener']);
    }

    // Laravel registers a listener on "{event}_pushed" that dispatches the
    // payload; with one typed dispatcher per event, the pushed events are
    // kept here until forgetPushed(), and each flush() dispatches them.
    public function push(T $event): void {
        $this->pushed[] = $event;
    }

    public async function flush(): Awaitable<void> {
        foreach ($this->pushed as $event)
            await $this->dispatch($event);
    }

    public function forgetPushed(): void {
        $this->pushed = vec[];
    }

    /**
     * Holds events dispatched while $callback runs, then dispatches them
     * after it returns. As in Laravel, a nested defer dispatches its own
     * events when it returns, held events are dropped when the callback
     * throws, and $events limits the deferral to those event classes.
     */
    public async function defer<TResult>(
        (function(): Awaitable<TResult>) $callback,
        ?keyset<string> $events = null,
    ): Awaitable<TResult> {
        $wasDeferring = $this->deferringEvents;
        $previousDeferredEvents = $this->deferredEvents;
        $previousEventsToDefer = $this->eventsToDefer;
        $this->deferringEvents = true;
        $this->deferredEvents = vec[];
        $this->eventsToDefer = $events;
        try {
            $result = await $callback();
            $this->deferringEvents = false;
            await $this->dispatchDeferred();
            return $result;
        } finally {
            $this->deferringEvents = $wasDeferring;
            $this->deferredEvents = $previousDeferredEvents;
            $this->eventsToDefer = $previousEventsToDefer;
        }
    }

    private async function dispatchDeferred(): Awaitable<void> {
        foreach ($this->deferredEvents as list($event, $tx, $halt)) {
            await $this->dispatchOrHalt($event, $tx, $halt);
        }
    }

    protected function shouldDeferEvent(T $event): bool {
        if (!$this->deferringEvents) return false;
        $events = $this->eventsToDefer;
        return $events is null ||
            (\is_object($event) && C\contains_key($events, \get_class($event)));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function setTransactionManagerResolver(
        (function(): ?\Hacklar\Transaction) $resolver,
    ): this {
        $this->transactionManagerResolver = $resolver;
        return $this;
    }

    protected function resolveTransactionManager(): ?\Hacklar\Transaction {
        $resolver = $this->transactionManagerResolver;
        return $resolver is null ? null : $resolver();
    }

    public function forget(): void {
        $this->trackRegistrations();
        $this->listeners = vec[];
    }

    public async function dispatchSafely(
        T $event,
        (function(\Throwable): void) $report,
    ): Awaitable<void> {
        $listeners = $this->prepareListeners($event);
        if ($this->shouldBroadcast($event))
            $listeners = Vec\concat(
                vec[async (T $event, ?\Hacklar\Transaction $tx) ==> {
                    await $this->broadcastEvent($event, $tx);
                    return null;
                }],
                $listeners,
            );
        foreach ($listeners as $listener) {
            try {
                await $listener($event, null);
            } catch (\Throwable $failure) {
                try {
                    $report($failure);
                } catch (\Throwable $_reportFailure) {
                    // Reporting a failure cannot interrupt delivery to other listeners.
                }
            }
        }
    }

    private function addListener(EventListener<T> $listener): void {
        $this->trackRegistrations();
        $this->listeners[] = shape(
            'position' => DeferredProviderEventContext::reservePosition(),
            'listener' => $listener,
            'collectResponse' => true,
        );
    }

    // The listeners that run for the event, including the activations of
    // providers deferred until it, in registration order.
    protected function prepareListeners(T $event): vec<EventListener<T>> {
        return Vec\map(
            $this->listenersFor($event),
            $registration ==> $registration['listener'],
        );
    }

    private function listenersFor(T $event): vec<EventListenerRegistration<T>> {
        $listeners = $this->listeners;
        $activations = DeferredProviderEventContext::activations($event);
        if (C\is_empty($activations)) return $listeners;

        foreach ($activations as list($position, $activate)) {
            $listener = async (T $_event, ?\Hacklar\Transaction $_tx) ==> {
                $activate();
                return null;
            };
            $listeners[] = shape(
                'position' => $position,
                'listener' => $listener,
                'collectResponse' => false,
            );
        }
        return Vec\sort_by($listeners, $entry ==> $entry['position']);
    }

    private function trackRegistrations(): void {
        $listeners = $this->listeners;
        DeferredProviderEventContext::onRollback(() ==> {
            $this->listeners = $listeners;
        });
    }

}
