namespace Hacklar;

use namespace HH\Lib\C;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\Events\{JobQueued, JobQueueing};
use type Illuminate\Queue\WorkerEvent;

final class JobEnqueueEvents {
    public function __construct(
        private Dispatcher<WorkerEvent> $events,
        private string $connection,
        private string $queue,
        private vec<QueueMessage> $messages,
    ) {}

    private function dispatch(WorkerEvent $event): Awaitable<void> {
        return $this->events->dispatchSafely($event, $failure ==> {
            \error_log($failure->getMessage());
        });
    }

    public async function queueing(): Awaitable<void> {
        foreach ($this->messages as $message) {
            await $this->dispatch(new JobQueueing(
                $this->connection,
                $this->queue,
                $message['name'],
                $message['payload'],
                self::delay($message),
            ));
        }
    }

    public async function queued(?Executor $executor = null): Awaitable<void> {
        $tx = $executor is TransactionAwareExecutor
            ? $executor->currentTransaction()
            : null;
        if ($tx is nonnull) $tx->afterCommit(() ==> $this->publish(null));
        else await $this->publish(null);
    }

    public function accepted(keyset<string> $ids): Awaitable<void> {
        return $this->publish($ids);
    }

    private async function publish(?keyset<string> $ids): Awaitable<void> {
        foreach ($this->messages as $message) {
            if ($ids is nonnull && !C\contains($ids, $message['id'])) continue;
            await $this->dispatch(new JobQueued(
                $this->connection,
                $this->queue,
                $message['id'],
                $message['name'],
                $message['payload'],
                self::delay($message),
            ));
        }
    }

    private static function delay(QueueMessage $message): int {
        $available = $message['at'];
        return $available - ($message['queued_at'] ?? $available);
    }

    public static function decodePayload(string $payload): mixed {
        $error = null;
        $decoded = \json_decode_with_error(
            $payload,
            inout $error,
            true,
            512,
            \JSON_FB_HACK_ARRAYS,
        );
        return $error is null ? $decoded : $payload;
    }
}
