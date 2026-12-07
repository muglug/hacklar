namespace Laravel\Workflow;

final class WorkflowCancelledEvent {
    public function __construct(
        public \Laravel\Workflow\WorkflowRunInfo $run,
        public ?string $reason,
    ) {}
}
