namespace Hacklar;
final class WorkflowRunInfo {
    public function __construct(
        public string $id,
        public string $name,
        public int $generation,
        public \Illuminate\Log\Context\Repository $context,
    ) {}
}

final class WorkflowCompleted {
    public function __construct(
        public \Hacklar\WorkflowRunInfo $run,
        public ?string $output,
    ) {}
}

final class WorkflowFailed {
    public function __construct(
        public \Hacklar\WorkflowRunInfo $run,
        public \Throwable $error,
    ) {}
}

final class WorkflowCancelledEvent {
    public function __construct(
        public \Hacklar\WorkflowRunInfo $run,
        public ?string $reason,
    ) {}
}

final class WorkflowEvents {
    private \Illuminate\Events\Dispatcher<\Hacklar\WorkflowCompleted>
        $completed;
    private \Illuminate\Events\Dispatcher<\Hacklar\WorkflowFailed> $failed;
    private \Illuminate\Events\Dispatcher<\Hacklar\WorkflowCancelledEvent>
        $cancelled;

    public function __construct(
        private ?\Illuminate\Log\Logger $logger = null,
    ) {
        $this->completed =
            new \Illuminate\Events\Dispatcher<\Hacklar\WorkflowCompleted>();
        $this->failed =
            new \Illuminate\Events\Dispatcher<\Hacklar\WorkflowFailed>();
        $this->cancelled = new \Illuminate\Events\Dispatcher<
            \Hacklar\WorkflowCancelledEvent,
        >();
    }

    public function completed(
    ): \Illuminate\Events\Dispatcher<\Hacklar\WorkflowCompleted> {
        return $this->completed;
    }

    public function failed(
    ): \Illuminate\Events\Dispatcher<\Hacklar\WorkflowFailed> {
        return $this->failed;
    }

    public function cancelled(
    ): \Illuminate\Events\Dispatcher<\Hacklar\WorkflowCancelledEvent> {
        return $this->cancelled;
    }

    public async function publishCompleted(
        \Hacklar\WorkflowRunInfo $run,
        ?string $output = null,
    ): Awaitable<void> {
        await $this->completed->dispatchSafely(
            new \Hacklar\WorkflowCompleted($run, $output),
            $this->reporter($run, 'completed'),
        );
    }

    public async function publishFailed(
        \Hacklar\WorkflowRunInfo $run,
        \Throwable $error,
    ): Awaitable<void> {
        await $this->failed->dispatchSafely(
            new \Hacklar\WorkflowFailed($run, $error),
            $this->reporter($run, 'failed'),
        );
    }

    public async function publishCancelled(
        \Hacklar\WorkflowRunInfo $run,
        ?string $reason = null,
    ): Awaitable<void> {
        await $this->cancelled->dispatchSafely(
            new \Hacklar\WorkflowCancelledEvent($run, $reason),
            $this->reporter($run, 'cancelled'),
        );
    }

    private function reporter(
        \Hacklar\WorkflowRunInfo $run,
        string $kind,
    ): (function(\Throwable): void) {
        return $failure ==> {
            $log = $this->logger?->forContext($run->context);
            $log?->log(
                \Hacklar\LogLevel::ERROR,
                'Workflow listener failed',
                dict[
                    'run_id' => $run->id,
                    'workflow' => $run->name,
                    'generation' => $run->generation,
                    'event' => $kind,
                    'exception' => \get_class($failure),
                ],
            );
        };
    }
}
