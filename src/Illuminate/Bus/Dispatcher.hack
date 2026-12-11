namespace Illuminate\Bus;

use type Illuminate\Contracts\Bus\{Command, DispatchResult};
use type Illuminate\Contracts\Bus\QueueingDispatcher;
use type Hacklar\{AfterResponseContext, JobQueue, QueuedCommand, Transaction};

type QueueResolver = (function(?string, ?string): JobQueue);

/**
 * Laravel's bus dispatcher. Commands are closures run in process or queued
 * bus commands (Hacklar\QueuedCommand) pushed to the job queue the queue
 * resolver opens for their connection and queue. batch(), findBatch() and
 * chain() follow Laravel: batches resolve the batch repository from the
 * container (the given one, else the global instance).
 */
final class Dispatcher implements QueueingDispatcher {
    private bool $allowsDispatchingAfterResponses = true;

    private \Illuminate\Queue\QueueRoutes $queueRoutes;

    // The pipes commands run in process are sent through.
    private vec<\HackCompat\Bus\CommandPipe> $pipes = vec[];

    public function __construct(
        private ?QueueResolver $queueResolver = null,
        ?\Illuminate\Queue\QueueRoutes $queueRoutes = null,
        private ?\Illuminate\Container\Container $container = null,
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
            $entry = $command->toQueueEntry();
            await $this->queueFor($command)
                ->dispatchSync($entry['name'], $entry['payload'], $transaction);
            return null;
        }
        return await $this->dispatchNow($command);
    }

    public function dispatchNow<T>(
        (function(): Awaitable<T>) $command,
    ): Awaitable<T> {
        $then = ((function(): Awaitable<T>) $command) ==> $command();
        foreach (\HH\Lib\Vec\reverse($this->pipes) as $pipe) {
            $next = $then;
            $then = ((function(): Awaitable<T>) $command) ==>
                $pipe->handle($command, $next);
        }
        return $then($command);
    }

    // Set the pipes commands run in process are sent through.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function pipeThrough(vec<\HackCompat\Bus\CommandPipe> $pipes): this {
        $this->pipes = $pipes;
        return $this;
    }

    public function dispatchToQueue(QueuedCommand $command): Awaitable<string> {
        $entry = $command->toQueueEntry();
        return $this->queueFor($command)
            ->push($entry['name'], $entry['payload'], $entry['delay'] ?? 0);
    }

    // Attempt to find the batch with the given ID.
    public function findBatch(string $batchId): Awaitable<?Batch> {
        return $this->container()->get<BatchRepository>()->find($batchId);
    }

    // Create a new batch of queueable jobs.
    public function batch(vec<BatchJob> $jobs): PendingBatch {
        return new PendingBatch($this->container(), $jobs);
    }

    // Create a new chain of queueable jobs.
    public function chain(
        vec<Chainable> $jobs = vec[],
    ): \Illuminate\Foundation\Bus\PendingChain {
        $jobs = ChainedBatch::prepareNestedChain($jobs);
        return new \Illuminate\Foundation\Bus\PendingChain(
            \HH\Lib\C\first($jobs),
            \HH\Lib\Vec\drop($jobs, 1),
            $this,
        );
    }

    private function container(): \Illuminate\Container\Container {
        return
            $this->container ?? \Illuminate\Container\Container::getInstance();
    }

    public async function bulk(
        Traversable<Command<mixed>> $jobs,
    ): Awaitable<void> {
        $groups = dict[];
        foreach ($jobs as $command) {
            if ($command is QueuedCommand) {
                $route = $this->routeFor($command);
                $key = \serialize($route);
                $groups[$key] ??= tuple($route, vec[]);
                $groups[$key][1][] = $command->toQueueEntry();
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
