namespace Illuminate\Events;

use namespace HH\Lib\{C, Vec};
use type Hacklar\{DeferredProviderEventContext, EventDecision};

type EventListener<T> = (function(T, ?\Hacklar\Transaction): Awaitable<mixed>);
type EventListenerRegistration<T> = shape(
    'position' => int,
    'listener' => EventListener<T>,
    'collectResponse' => bool,
);

<<__Sealed(\Illuminate\Support\Testing\Fakes\EventFake::class)>>
class Dispatcher<T> {
    private vec<EventListenerRegistration<T>> $listeners = vec[];
    private vec<EventListener<T>> $broadcasts = vec[];
    private vec<T> $pushed = vec[];
    private ?vec<(T, ?\Hacklar\Transaction)> $deferred = null;

    public function onBroadcast(
        (function(T, ?\Hacklar\Transaction): Awaitable<void>) $broadcast,
    ): void {
        $this->trackRegistrations();
        $this->broadcasts[] = async (T $event, ?\Hacklar\Transaction $tx) ==> {
            await $broadcast($event, $tx);
            return null;
        };
    }

    public function listen((function(T): Awaitable<void>) $listener): void {
        $this->listenAtDispatch(($event, $_tx) ==> $listener($event));
    }

    /**
     * Laravel subscribers are objects with a subscribe($events) method. A
     * Hack subscriber is that method as a function: it receives the
     * dispatcher and registers its listeners.
     */
    public function subscribe((function(this): void) $subscriber): void {
        $subscriber($this);
    }

    public function listenForResponse(
        (function(T): Awaitable<mixed>) $listener,
    ): void {
        $this->addListener(($event, $_tx) ==> $listener($event));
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
        $this->listenAtDispatch(async (
            T $event,
            ?\Hacklar\Transaction $tx,
        ) ==> {
            if ($tx is null) await $listener($event);
            else $tx->afterCommit(() ==> $listener($event));
        });
    }
    public function background(
        \Illuminate\Support\Defer\DeferredCallbackCollection $deferred,
        T $event,
        ?\Hacklar\Transaction $tx = null,
    ): void {
        $task = () ==> $this->dispatch($event);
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
        $this->listenAtDispatch(async (
            T $event,
            ?\Hacklar\Transaction $tx,
        ) ==> {
            $when = $options['when'] ?? null;
            if ($when is nonnull && !$when($event)) return;
            $payload = $encode($event);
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
        });
    }

    public function afterCommit(\Hacklar\Transaction $tx, T $event): void {
        $tx->afterCommit(() ==> $this->dispatch($event));
    }

    public async function dispatch(
        T $event,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<void> {
        await $this->dispatchResponses($event, $tx);
    }

    public async function dispatchResponses(
        T $event,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<vec<mixed>> {
        $deferred = $this->deferred;
        if ($deferred is nonnull) {
            $deferred[] = tuple($event, $tx);
            $this->deferred = $deferred;
            return vec[];
        }
        foreach ($this->broadcasts as $broadcast)
            await $broadcast($event, $tx);
        $responses = vec[];
        foreach ($this->listenersFor($event) as $registration) {
            $listener = $registration['listener'];
            $response = await $listener($event, $tx);
            if ($response is EventDecision && $response->isVeto()) break;
            if ($registration['collectResponse']) $responses[] = $response;
        }
        return $responses;
    }

    public async function until(
        T $event,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<mixed> {
        foreach ($this->broadcasts as $broadcast)
            await $broadcast($event, $tx);
        foreach ($this->listenersFor($event) as $registration) {
            $listener = $registration['listener'];
            $response = await $listener($event, $tx);
            if ($response is nonnull) return $response;
        }
        return null;
    }

    public function hasListeners(): bool {
        return !C\is_empty($this->listeners) || !C\is_empty($this->broadcasts);
    }

    public function getListeners(): vec<EventListener<T>> {
        return Vec\concat(
            $this->broadcasts,
            Vec\map($this->listeners, $entry ==> $entry['listener']),
        );
    }

    public function getRawListeners(): vec<EventListener<T>> {
        return Vec\map($this->listeners, $entry ==> $entry['listener']);
    }

    // Laravel queues payloads under "{event}_pushed" until flush; with one
    // typed dispatcher per event, the pushed events are kept here.
    public function push(T $event): void {
        $this->pushed[] = $event;
    }

    public async function flush(): Awaitable<void> {
        $pushed = $this->pushed;
        $this->pushed = vec[];
        foreach ($pushed as $event)
            await $this->dispatch($event);
    }

    public function forgetPushed(): void {
        $this->pushed = vec[];
    }

    // Holds events dispatched while $callback runs, then dispatches them,
    // even when it throws, as Laravel's finally block does. Inside an outer
    // defer, they join the outer batch.
    public async function defer<TResult>(
        (function(): Awaitable<TResult>) $callback,
    ): Awaitable<TResult> {
        $outer = $this->deferred;
        $this->deferred = vec[];
        try {
            $result = await $callback();
        } catch (\Throwable $failure) {
            await $this->release($outer);
            throw $failure;
        }
        await $this->release($outer);
        return $result;
    }

    private async function release(
        ?vec<(T, ?\Hacklar\Transaction)> $outer,
    ): Awaitable<void> {
        foreach ($this->takeDeferred($outer) as list($event, $tx)) {
            await $this->dispatch($event, $tx);
        }
    }

    private function takeDeferred(
        ?vec<(T, ?\Hacklar\Transaction)> $restore,
    ): vec<(T, ?\Hacklar\Transaction)> {
        $held = $this->deferred;
        $this->deferred = $restore;
        return $held ?? vec[];
    }

    public function forget(): void {
        $this->trackRegistrations();
        $this->listeners = vec[];
    }

    public async function dispatchSafely(
        T $event,
        (function(\Throwable): void) $report,
    ): Awaitable<void> {
        $listeners = Vec\concat(
            $this->broadcasts,
            Vec\map(
                $this->listenersFor($event),
                $registration ==> $registration['listener'],
            ),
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
        $broadcasts = $this->broadcasts;
        DeferredProviderEventContext::onRollback(() ==> {
            $this->listeners = $listeners;
            $this->broadcasts = $broadcasts;
        });
    }

}
