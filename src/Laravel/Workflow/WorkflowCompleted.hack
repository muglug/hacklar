namespace Laravel\Workflow;

final class WorkflowCompleted {
    public function __construct(
        public \Laravel\Workflow\WorkflowRunInfo $run,
        public ?string $output,
    ) {}
}
