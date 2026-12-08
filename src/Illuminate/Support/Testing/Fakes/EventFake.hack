namespace Illuminate\Support\Testing\Fakes;

use namespace Hacklar;
use namespace HH\Lib\{C, Vec};
/**
 * Records the events it intercepts. Laravel's fake wraps the application
 * dispatcher; here the wrapped dispatcher is optional, and events the fake
 * lets through reach it (or the fake's own listeners without one). Events
 * are picked by the type argument where Laravel takes class names or a
 * closure typed by its parameter (which needs closure reflection), and
 * except() and the constructor take truth tests where Laravel also takes
 * event names. The closure-reflection helpers, __call and the forwarding
 * helpers are not ported.
 */
final class EventFake<T>
    extends \Illuminate\Events\Dispatcher<T>
    implements Fake {
    private vec<T> $recorded = vec[];
    // The truth tests for events that should be dispatched, not faked.
    private vec<(function(T): bool)> $eventsToDispatch = vec[];
    public function __construct(
        private ?(function(T): bool) $intercept = null,
        private ?\Illuminate\Events\Dispatcher<T> $dispatcher = null,
    ) {
        parent::__construct();
    }
    <<__Override>>
    public async function dispatch(
        T $event,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<?vec<mixed>> {
        if ($this->record($event, $tx)) return null;
        if ($this->dispatcher is nonnull)
            return await $this->dispatcher->dispatch($event, $tx);
        return await parent::dispatch($event, $tx);
    }
    <<__Override>>
    public async function until(
        T $event,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<mixed> {
        if ($this->record($event, $tx)) return null;
        if ($this->dispatcher is nonnull)
            return await $this->dispatcher->until($event, $tx);
        return await parent::until($event, $tx);
    }
    <<__Override>>
    public async function dispatchSafely(
        T $event,
        (function(\Throwable): void) $report,
    ): Awaitable<void> {
        if ($this->record($event)) return;
        if ($this->dispatcher is nonnull)
            await $this->dispatcher->dispatchSafely($event, $report);
        else
            await parent::dispatchSafely($event, $report);
    }
    private function record(T $event, ?\Hacklar\Transaction $tx = null): bool {
        if (!$this->shouldFakeEvent($event)) return false;
        $this->fakeEvent($event, $tx);
        return true;
    }

    // Specify the events that should be dispatched instead of faked.
    public function except((function(T): bool) ...$eventsToDispatch): this {
        $this->eventsToDispatch =
            Vec\concat($this->eventsToDispatch, $eventsToDispatch);
        return $this;
    }

    // Determine whether an event should be dispatched or not.
    protected function shouldDispatchEvent(T $event): bool {
        return C\any($this->eventsToDispatch, $test ==> $test($event));
    }

    // Determine if an event should be faked or actually dispatched.
    protected function shouldFakeEvent(T $event): bool {
        if ($this->shouldDispatchEvent($event)) return false;
        $when = $this->intercept;
        return $when is null || $when($event);
    }

    /**
     * Push the event onto the fake events list immediately, or once the
     * transaction commits for a ShouldDispatchAfterCommit event dispatched
     * inside one. Laravel resolves db.transactions from the container;
     * here the dispatch's transaction is used.
     */
    protected function fakeEvent(T $event, ?\Hacklar\Transaction $tx): void {
        if (
            $event is \Illuminate\Contracts\Events\ShouldDispatchAfterCommit &&
            $tx is nonnull
        ) {
            $tx->afterCommit(async () ==> {
                $this->recorded[] = $event;
            });
            return;
        }
        $this->recorded[] = $event;
    }

    // Assert if an event has a listener attached to it: a callback given
    // to listen(), or the name of a queued listener.
    public function assertListening(
        \Illuminate\Events\EventListenerSource<T> $expectedListener,
    ): void {
        $dispatcher = $this->dispatcher ?? $this;
        invariant(
            $dispatcher->hasListener($expectedListener),
            '%s',
            'The event does not have the ['.
            ($expectedListener is string ? $expectedListener : 'Closure').
            '] listener attached to it',
        );
    }
    public function recorded(): vec<T> {
        return $this->recorded;
    }

    // Laravel's dispatchedEvents(), as recorded in order.
    public function dispatchedEvents(): vec<T> {
        return $this->recorded;
    }

    // Laravel picks events by class name; here the event type is the type
    // argument, and its callback receives the event narrowed to it.
    public function dispatched<<<__Enforceable>> reify TEvent as T>(
        ?(function(TEvent): bool) $callback = null,
    ): vec<TEvent> {
        $matches = vec[];
        foreach ($this->recorded as $event) {
            if (!($event is TEvent)) continue;
            if ($callback is null || $callback($event)) $matches[] = $event;
        }
        return $matches;
    }

    public function hasDispatched<<<__Enforceable>> reify TEvent as T>(): bool {
        return !C\is_empty($this->dispatched<TEvent>());
    }

    public function assertDispatched<<<__Enforceable>> reify TEvent as T>(
        ?(function(TEvent): bool) $callback = null,
    ): void {
        invariant(
            !C\is_empty($this->dispatched<TEvent>($callback)),
            'The expected event was not dispatched',
        );
    }

    public function assertDispatchedTimes<<<__Enforceable>> reify TEvent as T>(
        int $times = 1,
    ): void {
        $count = C\count($this->dispatched<TEvent>());
        invariant(
            $count === $times,
            'The expected event was dispatched %d times instead of %d times',
            $count,
            $times,
        );
    }

    public function assertDispatchedOnce<<<__Enforceable>> reify TEvent as T>(
    ): void {
        $this->assertDispatchedTimes<TEvent>(1);
    }

    public function assertNotDispatched<<<__Enforceable>> reify TEvent as T>(
        ?(function(TEvent): bool) $callback = null,
    ): void {
        invariant(
            C\is_empty($this->dispatched<TEvent>($callback)),
            'The unexpected event was dispatched',
        );
    }

    public function assertNothingDispatched(): void {
        $count = C\count($this->recorded);
        invariant($count === 0, '%d unexpected events were dispatched', $count);
    }
}
