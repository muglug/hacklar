namespace Lara;

type QueuedListenerOptions<T> = shape(
  ?'when' => (function(T): bool),
  ?'debounce' => (function(T): string),
  ?'max_wait' => int,
  ?'middleware' => vec<JobMiddleware>,
);

<<__Sealed(Testing\FakeEvents::class)>>
class Events<T> {
  private vec<(function(T, ?Transaction): Awaitable<void>)> $listeners = vec[];
  private vec<(function(T, ?Transaction): Awaitable<void>)> $broadcasts = vec[];

  public function onBroadcast(
    (function(T, ?Transaction): Awaitable<void>) $broadcast,
  ): void {
    $this->broadcasts[] = $broadcast;
  }

  public function listen((function(T): Awaitable<void>) $listener): void {
    $this->listeners[] = ($event, $_tx) ==> $listener($event);
  }

  public function listenAtDispatch(
    (function(T, ?Transaction): Awaitable<void>) $listener,
  ): void {
    $this->listeners[] = $listener;
  }
  public function listenAfterCommit(
    (function(T): Awaitable<void>) $listener,
  ): void {
    $this->listeners[] = async (T $event, ?Transaction $tx) ==> {
      if ($tx is null) await $listener($event);
      else $tx->afterCommit(() ==> $listener($event));
    };
  }
  public function background(
    Deferred $deferred,
    T $event,
    ?Transaction $tx = null,
  ): void {
    $task = () ==> $this->dispatch($event);
    if ($tx is null) $deferred->push($task);
    else
      $tx->afterCommit(async () ==> {
        $deferred->push($task);
      });
  }
  public function listenQueued(
    JobQueue $jobs,
    string $name,
    (function(T): string) $encode,
    (function(string): T) $decode,
    (function(T): Awaitable<void>) $listener,
    int $delay = 0,
    QueuedListenerOptions<T> $options = shape(),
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
    $this->listeners[] = async (T $event, ?Transaction $tx) ==> {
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
    };
  }

  public function afterCommit(Transaction $tx, T $event): void {
    $tx->afterCommit(() ==> $this->dispatch($event));
  }

  public async function dispatch(
    T $event,
    ?Transaction $tx = null,
  ): Awaitable<void> {
    $broadcastFailure = null;
    foreach ($this->broadcasts as $broadcast) {
      try {
        await $broadcast($event, $tx);
      } catch (\Throwable $failure) {
        $broadcastFailure ??= $failure;
      }
    }
    foreach ($this->listeners as $listener)
      await $listener($event, $tx);
    if ($broadcastFailure is nonnull) throw $broadcastFailure;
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
