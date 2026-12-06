namespace Illuminate\Events;

use type Hacklar\EventDecision;

type EventListener<T> = (function(T, ?\Hacklar\Transaction): Awaitable<mixed>);

<<__Sealed(\Illuminate\Support\Testing\Fakes\EventFake::class)>>
class Dispatcher<T> {
    private vec<EventListener<T>> $listeners = vec[];
    private vec<EventListener<T>> $broadcasts = vec[];

    public function onBroadcast(
        (function(T, ?\Hacklar\Transaction): Awaitable<void>) $broadcast,
    ): void {
        $this->broadcasts[] = async (T $event, ?\Hacklar\Transaction $tx) ==> {
            await $broadcast($event, $tx);
            return null;
        };
    }

    public function listen((function(T): Awaitable<void>) $listener): void {
        $this->listenAtDispatch(($event, $_tx) ==> $listener($event));
    }

    public function listenForResponse(
        (function(T): Awaitable<mixed>) $listener,
    ): void {
        $this->listeners[] = ($event, $_tx) ==> $listener($event);
    }

    public function listenAtDispatch(
        (function(T, ?\Hacklar\Transaction): Awaitable<void>) $listener,
    ): void {
        $this->listeners[] = async (T $event, ?\Hacklar\Transaction $tx) ==> {
            await $listener($event, $tx);
            return null;
        };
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
        foreach ($this->broadcasts as $broadcast)
            await $broadcast($event, $tx);
        $responses = vec[];
        foreach ($this->listeners as $listener) {
            $response = await $listener($event, $tx);
            if ($response is EventDecision && $response->isVeto()) break;
            $responses[] = $response;
        }
        return $responses;
    }

    public async function until(
        T $event,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<mixed> {
        foreach ($this->broadcasts as $broadcast)
            await $broadcast($event, $tx);
        foreach ($this->listeners as $listener) {
            $response = await $listener($event, $tx);
            if ($response is nonnull) return $response;
        }
        return null;
    }

    public function forget(): void {
        $this->listeners = vec[];
    }

    public async function dispatchSafely(
        T $event,
        (function(\Throwable): void) $report,
    ): Awaitable<void> {
        foreach (
            \HH\Lib\Vec\concat($this->broadcasts, $this->listeners) as $listener
        ) {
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
}
