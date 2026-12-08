namespace Illuminate\Support\Testing\Fakes;

use namespace Hacklar;
use namespace HH\Lib\{C, Vec};
// Records the events it intercepts. Laravel's fake wraps the application
// dispatcher; here the wrapped dispatcher is optional, and events the fake
// lets through reach it (or the fake's own listeners without one).
final class EventFake<T>
    extends \Illuminate\Events\Dispatcher<T>
    implements Fake {
    private vec<T> $recorded = vec[];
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
        if ($this->record($event)) return null;
        if ($this->dispatcher is nonnull)
            return await $this->dispatcher->dispatch($event, $tx);
        return await parent::dispatch($event, $tx);
    }
    <<__Override>>
    public async function until(
        T $event,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<mixed> {
        if ($this->record($event)) return null;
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
    private function record(T $event): bool {
        $when = $this->intercept;
        if ($when is nonnull && !$when($event)) return false;
        $this->recorded[] = $event;
        return true;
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
