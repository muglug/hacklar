namespace Laravel\Workflow;

final class WorkflowRunInfo {
    public function __construct(
        public string $id,
        public string $name,
        public int $generation,
        public \Illuminate\Log\Context\Repository $context,
    ) {}
}
