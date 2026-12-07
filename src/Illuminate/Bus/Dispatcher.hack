namespace Illuminate\Bus;

use type Illuminate\Contracts\Bus\{Command, DispatchResult};
use type Illuminate\Contracts\Bus\QueueingDispatcher;
use type Hacklar\{AfterResponseContext, JobQueue, QueuedCommand, Transaction};

type QueueResolver = (function(?string, ?string): JobQueue);

final class Dispatcher implements QueueingDispatcher {
    private bool $allowsDispatchingAfterResponses = true;

    private \Illuminate\Queue\QueueRoutes $queueRoutes;

    public function __construct(
        private ?QueueResolver $queueResolver = null,
        ?\Illuminate\Queue\QueueRoutes $queueRoutes = null,
    ) {
        $this->queueRoutes =
            $queueRoutes ?? new \Illuminate\Queue\QueueRoutes();
    }

    public async function dispatch<T>(
        Command<T> $command,
    ): Awaitable<DispatchResult<T>> {
        if ($command is QueuedCommand) {
            return shape('job_id' => await $this->dispatchToQueue($command));
        }
        return shape('result' => await $this->dispatchNow($command));
    }

    public async function dispatchSync<T>(
        Command<T> $command,
        ?Transaction $transaction = null,
    ): Awaitable<?T> {
        if ($command is QueuedCommand) {
            $entry = $command->entry;
            await $this->queueFor($command)
                ->dispatchSync($entry['name'], $entry['payload'], $transaction);
            return null;
        }
        return await $this->dispatchNow($command);
    }

    public function dispatchNow<T>(
        (function(): Awaitable<T>) $command,
    ): Awaitable<T> {
        return $command();
    }

    public function dispatchToQueue(QueuedCommand $command): Awaitable<string> {
        $entry = $command->entry;
        return $this->queueFor($command)
            ->push($entry['name'], $entry['payload'], $entry['delay'] ?? 0);
    }

    public async function bulk(
        Traversable<Command<mixed>> $commands,
    ): Awaitable<void> {
        $groups = dict[];
        foreach ($commands as $command) {
            if ($command is QueuedCommand) {
                $route = $this->routeFor($command);
                $key = \serialize($route);
                $groups[$key] ??= tuple($route, vec[]);
                $groups[$key][1][] = $command->entry;
            } else {
                await $this->dispatchNow($command);
            }
        }
        foreach ($groups as list(list($connection, $queue), $entries))
            await $this->resolveQueue($connection, $queue)->bulk($entries);
    }

    public async function dispatchAfterResponse<T>(
        Command<T> $command,
    ): Awaitable<void> {
        $context = AfterResponseContext::current();
        $report = $context[1] ?? null;
        $work = async () ==> {
            try {
                await $this->dispatchSync($command);
            } catch (\Throwable $failure) {
                if ($report is nonnull) $report($failure);
                else
                    \error_log(
                        'After-response dispatch failed: '.\get_class($failure),
                    );
            }
        };
        $callbacks = $context[0] ?? null;
        if ($this->allowsDispatchingAfterResponses && $callbacks is nonnull)
            $callbacks->push($work);
        else await $work();
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Preserve Laravel's fluent dispatch configuration. */
    public function withDispatchingAfterResponses(): this {
        $this->allowsDispatchingAfterResponses = true;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Preserve Laravel's fluent dispatch configuration. */
    public function withoutDispatchingAfterResponses(): this {
        $this->allowsDispatchingAfterResponses = false;
        return $this;
    }

    public function resolveConnectionFromQueueRoute(
        QueuedCommand $queueable,
    ): ?string {
        return $this->queueRoutes()->getConnection($queueable);
    }

    public function resolveQueueFromQueueRoute(
        QueuedCommand $queueable,
    ): ?string {
        return $this->queueRoutes()->getQueue($queueable);
    }

    protected function queueRoutes(): \Illuminate\Queue\QueueRoutes {
        return $this->queueRoutes;
    }

    // The command's own connection and queue, falling back to its route,
    // with the queue forwarded for that connection.
    private function routeFor(QueuedCommand $command): (?string, ?string) {
        $connection = $command->connection ??
            $this->resolveConnectionFromQueueRoute($command);
        $queue = $command->queue ?? $this->resolveQueueFromQueueRoute($command);
        if ($queue is nonnull)
            $queue = $this->queueRoutes()->forwardedQueue($queue, $connection);
        return tuple($connection, $queue);
    }

    private function queueFor(QueuedCommand $command): JobQueue {
        list($connection, $queue) = $this->routeFor($command);
        return $this->resolveQueue($connection, $queue);
    }

    private function resolveQueue(
        ?string $connection,
        ?string $queue,
    ): JobQueue {
        $resolve = $this->queueResolver;
        if ($resolve is null) {
            throw new \RuntimeException(
                'A queue resolver is required to dispatch a queued command.',
            );
        }
        return $resolve($connection, $queue);
    }
}
