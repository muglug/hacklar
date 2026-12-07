namespace Laravel\Workflow;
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
        public \Laravel\Workflow\WorkflowRunInfo $run,
        public ?string $output,
    ) {}
}

final class WorkflowFailed {
    public function __construct(
        public \Laravel\Workflow\WorkflowRunInfo $run,
        public \Throwable $error,
    ) {}
}

final class WorkflowCancelledEvent {
    public function __construct(
        public \Laravel\Workflow\WorkflowRunInfo $run,
        public ?string $reason,
    ) {}
}

final class WorkflowEvents {
    private \Illuminate\Events\Dispatcher<\Laravel\Workflow\WorkflowCompleted>
        $completed;
    private \Illuminate\Events\Dispatcher<\Laravel\Workflow\WorkflowFailed>
        $failed;
    private \Illuminate\Events\Dispatcher<
        \Laravel\Workflow\WorkflowCancelledEvent,
    > $cancelled;

    public function __construct(
        private ?\Illuminate\Log\Logger $logger = null,
    ) {
        $this->completed = new \Illuminate\Events\Dispatcher<
            \Laravel\Workflow\WorkflowCompleted,
        >();
        $this->failed = new \Illuminate\Events\Dispatcher<
            \Laravel\Workflow\WorkflowFailed,
        >();
        $this->cancelled = new \Illuminate\Events\Dispatcher<
            \Laravel\Workflow\WorkflowCancelledEvent,
        >();
    }

    public function completed(
    ): \Illuminate\Events\Dispatcher<\Laravel\Workflow\WorkflowCompleted> {
        return $this->completed;
    }

    public function failed(
    ): \Illuminate\Events\Dispatcher<\Laravel\Workflow\WorkflowFailed> {
        return $this->failed;
    }

    public function cancelled(
    ): \Illuminate\Events\Dispatcher<\Laravel\Workflow\WorkflowCancelledEvent> {
        return $this->cancelled;
    }

    public async function publishCompleted(
        \Laravel\Workflow\WorkflowRunInfo $run,
        ?string $output = null,
    ): Awaitable<void> {
        await $this->completed->dispatchSafely(
            new \Laravel\Workflow\WorkflowCompleted($run, $output),
            $this->reporter($run, 'completed'),
        );
    }

    public async function publishFailed(
        \Laravel\Workflow\WorkflowRunInfo $run,
        \Throwable $error,
    ): Awaitable<void> {
        await $this->failed->dispatchSafely(
            new \Laravel\Workflow\WorkflowFailed($run, $error),
            $this->reporter($run, 'failed'),
        );
    }

    public async function publishCancelled(
        \Laravel\Workflow\WorkflowRunInfo $run,
        ?string $reason = null,
    ): Awaitable<void> {
        await $this->cancelled->dispatchSafely(
            new \Laravel\Workflow\WorkflowCancelledEvent($run, $reason),
            $this->reporter($run, 'cancelled'),
        );
    }

    private function reporter(
        \Laravel\Workflow\WorkflowRunInfo $run,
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
