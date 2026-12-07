namespace Laravel\Workflow;

type WorkflowWait = shape(
    'kind' => string,
    'key' => string,
    'name' => string,
    'position' => int,
    ?'deadline' => int,
);

final class WorkflowSuspended extends \Exception {
    public function __construct(
        public int $resumeAt,
        public vec<\Laravel\Workflow\WorkflowWait> $waits = vec[],
    ) {
        parent::__construct('Workflow suspended');
    }
}
