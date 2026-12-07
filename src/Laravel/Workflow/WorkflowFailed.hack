namespace Laravel\Workflow;

final class WorkflowFailed {
    public function __construct(
        public \Laravel\Workflow\WorkflowRunInfo $run,
        public \Throwable $error,
    ) {}
}
