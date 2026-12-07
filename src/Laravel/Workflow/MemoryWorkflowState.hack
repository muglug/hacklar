namespace Laravel\Workflow;

type MemoryWorkflowMessage = shape('value' => string, 'at' => int);

final class MemoryWorkflowState {
    public ?string $lease = null;
    public int $until = 0;
    public bool $pending = true;
    public dict<string, \Laravel\Workflow\WorkflowWait> $waits = dict[];
    public keyset<string> $ready = keyset[];
    public dict<string, string> $journal = dict[];
    public dict<string, vec<\Laravel\Workflow\MemoryWorkflowMessage>>
        $messages = dict[];
    public dict<string, dict<string, int>> $requests = dict[];
    public keyset<string> $tokens = keyset[];

    public function __construct(
        public \Laravel\Workflow\DriverRun $run,
        public bool $purge,
        public ?string $key,
        public ?string $unique,
    ) {}
}
