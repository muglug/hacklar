namespace Lara;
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
        public \Lara\WorkflowRunInfo $run,
        public ?string $output,
    ) {}
}

final class WorkflowFailed {
    public function __construct(
        public \Lara\WorkflowRunInfo $run,
        public \Throwable $error,
    ) {}
}

final class WorkflowCancelledEvent {
    public function __construct(
        public \Lara\WorkflowRunInfo $run,
        public ?string $reason,
    ) {}
}

final class WorkflowEvents {
    private \Illuminate\Events\Dispatcher<\Lara\WorkflowCompleted> $completed;
    private \Illuminate\Events\Dispatcher<\Lara\WorkflowFailed> $failed;
    private \Illuminate\Events\Dispatcher<\Lara\WorkflowCancelledEvent>
        $cancelled;

    public function __construct(
        private ?\Illuminate\Log\Logger $logger = null,
    ) {
        $this->completed =
            new \Illuminate\Events\Dispatcher<\Lara\WorkflowCompleted>();
        $this->failed =
            new \Illuminate\Events\Dispatcher<\Lara\WorkflowFailed>();
        $this->cancelled =
            new \Illuminate\Events\Dispatcher<\Lara\WorkflowCancelledEvent>();
    }

    public function completed(
    ): \Illuminate\Events\Dispatcher<\Lara\WorkflowCompleted> {
        return $this->completed;
    }

    public function failed(
    ): \Illuminate\Events\Dispatcher<\Lara\WorkflowFailed> {
        return $this->failed;
    }

    public function cancelled(
    ): \Illuminate\Events\Dispatcher<\Lara\WorkflowCancelledEvent> {
        return $this->cancelled;
    }

    public async function publishCompleted(
        \Lara\WorkflowRunInfo $run,
        ?string $output = null,
    ): Awaitable<void> {
        await $this->completed->dispatchSafely(
            new \Lara\WorkflowCompleted($run, $output),
            $this->reporter($run, 'completed'),
        );
    }

    public async function publishFailed(
        \Lara\WorkflowRunInfo $run,
        \Throwable $error,
    ): Awaitable<void> {
        await $this->failed->dispatchSafely(
            new \Lara\WorkflowFailed($run, $error),
            $this->reporter($run, 'failed'),
        );
    }

    public async function publishCancelled(
        \Lara\WorkflowRunInfo $run,
        ?string $reason = null,
    ): Awaitable<void> {
        await $this->cancelled->dispatchSafely(
            new \Lara\WorkflowCancelledEvent($run, $reason),
            $this->reporter($run, 'cancelled'),
        );
    }

    private function reporter(
        \Lara\WorkflowRunInfo $run,
        string $kind,
    ): (function(\Throwable): void) {
        return $failure ==> {
            $log = $this->logger?->forContext($run->context);
            $log?->log(
                \Lara\LogLevel::ERROR,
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
