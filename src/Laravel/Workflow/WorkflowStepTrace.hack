namespace Laravel\Workflow;

type WorkflowStepSnapshot = shape(
    'name' => string,
    'kind' => string,
    'status' => string,
    'attempts' => int,
    'output' => ?string,
    'error' => ?string,
    'resume_at' => ?int,
);

final class WorkflowStepTrace {
    private dict<string, \Laravel\Workflow\WorkflowStepSnapshot> $steps =
        dict[];

    public function __construct(private dict<string, string> $replacements) {}

    public function replacement(string $name): ?string {
        return $this->replacements[$name] ?? null;
    }

    public function snapshots(): vec<\Laravel\Workflow\WorkflowStepSnapshot> {
        return vec($this->steps);
    }

    public function begin(string $key, string $name, string $kind): void {
        $step = $this->steps[$key] ?? null;
        $this->steps[$key] = shape(
            'name' => $name,
            'kind' => $kind,
            'status' => 'running',
            'attempts' => ($step['attempts'] ?? 0) + 1,
            'output' => null,
            'error' => null,
            'resume_at' => null,
        );
    }

    public function complete(
        string $key,
        string $name,
        string $kind,
        string $value,
    ): void {
        $step = $this->steps[$key] ?? null;
        $this->steps[$key] = shape(
            'name' => $name,
            'kind' => $kind,
            'status' => 'completed',
            'attempts' => $step['attempts'] ?? 0,
            'output' => $value,
            'error' => null,
            'resume_at' => null,
        );
    }

    public function fail(
        string $key,
        string $error,
        ?int $resumeAt = null,
    ): void {
        $step = ($this->steps[$key] ?? null) as nonnull;
        $step['status'] = $resumeAt is null ? 'failed' : 'retrying';
        $step['error'] = $error;
        $step['resume_at'] = $resumeAt;
        $this->steps[$key] = $step;
    }

    public function suspend(string $key, int $resumeAt): void {
        $step = ($this->steps[$key] ?? null) as nonnull;
        $step['status'] = 'waiting';
        $step['resume_at'] = $resumeAt;
        $this->steps[$key] = $step;
    }
}
