namespace Laravel\Workflow\Testing;

use namespace HH\Lib\{C, Vec};
use namespace Hacklar;
type WorkflowTestOptions = shape(
    ?'at' => int,
    ?'tokens' => vec<string>,
    ?'attributes' => dict<string, string>,
    ?'steps' => dict<string, string>,
);

final class WorkflowRun implements \IAsyncDisposable {
    private function __construct(
        private \Illuminate\Database\Connection $db,
        private \Hacklar\JobQueue $queue,
        private \Laravel\Workflow\MemoryWorkflowDriver $driver,
        private \Hacklar\Clock $clock,
        private \Laravel\Workflow\WorkflowStepTrace $trace,
        public string $id,
    ) {}

    <<__ReturnDisposable>>
    public static async function start(
        string $name,
        string $payload,
        (function(\Hacklar\JobQueue): void) $register,
        \Laravel\Workflow\Testing\WorkflowTestOptions $options = shape(),
    ): Awaitable<\Laravel\Workflow\Testing\WorkflowRun> {
        $clock = new \Hacklar\Clock('UTC', $options['at'] ?? \time());
        $driver = new \Laravel\Workflow\MemoryWorkflowDriver($clock);
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
            ':memory:',
        );
        try {
            $queue = (new \Hacklar\JobQueue($db))->withWorkflowDriver(
                $driver,
                'test',
            );
            $register($queue);
            $id = await $queue->startWorkflow(
                $name,
                $payload,
                null,
                $options['attributes'] ?? dict[],
                false,
                null,
                $options['tokens'] ?? vec[],
            );
            $trace = new \Laravel\Workflow\WorkflowStepTrace(
                $options['steps'] ?? dict[],
            );
            $driver->traceSteps($id, $trace);
            await $queue->advanceWorkflow($id);
            return new self($db, $queue, $driver, $clock, $trace, $id);
        } catch (\Throwable $error) {
            await $db->close();
            throw $error;
        }
    }

    public function travel(int $seconds): void {
        $this->clock->advance($seconds);
    }

    public function advance(): Awaitable<bool> {
        return $this->queue->advanceWorkflow($this->id);
    }

    public async function resume(
        string $token,
        string $value,
        ?string $requestKey = null,
    ): Awaitable<\Laravel\Workflow\WorkflowTokenResume> {
        $result = await $this->queue
            ->resumeWorkflow($token, $value, $requestKey, $this->id);
        if ($result['run_id'] === $this->id) await $this->advance();
        return $result;
    }

    public async function snapshot(): Awaitable<\Laravel\Workflow\DriverRun> {
        $run = await $this->driver->find($this->id);
        invariant($run is nonnull, 'Test workflow %s is missing', $this->id);
        return $run;
    }

    public async function assertStatus(string $state): Awaitable<void> {
        $run = await $this->snapshot();
        invariant(
            $run['state'] === $state,
            'Expected workflow %s to be %s, got %s',
            $this->id,
            $state,
            $run['state'],
        );
    }

    public async function assertOutput(?string $expected): Awaitable<void> {
        $run = await $this->snapshot();
        invariant(
            $run['output'] === $expected,
            'Unexpected output for workflow %s',
            $this->id,
        );
    }

    public async function assertWaitingFor(string $token): Awaitable<void> {
        invariant(
            await $this->queue->waitingWorkflow($token) === $this->id,
            'Expected workflow %s to be waiting for %s',
            $this->id,
            $token,
        );
    }

    public function steps(
        ?string $name = null,
    ): vec<\Laravel\Workflow\WorkflowStepSnapshot> {
        $steps = $this->trace->snapshots();
        return $name is null
            ? $steps
            : Vec\filter($steps, $step ==> $step['name'] === $name);
    }

    public function assertStepRan(string $name): void {
        invariant(
            C\any(
                $this->steps($name),
                $step ==> $step['status'] === 'completed',
            ),
            'Expected step %s to complete in workflow %s',
            $name,
            $this->id,
        );
    }

    public function assertStepNotRan(string $name): void {
        invariant(
            C\is_empty($this->steps($name)),
            'Unexpected step %s in workflow %s',
            $name,
            $this->id,
        );
    }

    public function assertStepTries(string $name, int $expected): void {
        $steps = $this->steps($name);
        invariant(
            !C\is_empty($steps),
            'Step %s was not reached in workflow %s',
            $name,
            $this->id,
        );
        $attempts = 0;
        foreach ($steps as $step)
            $attempts += $step['attempts'];
        invariant(
            $attempts === $expected,
            'Expected %d tries for step %s in workflow %s, got %d',
            $expected,
            $name,
            $this->id,
            $attempts,
        );
    }

    public async function assertRetrying(string $name): Awaitable<void> {
        $run = await $this->snapshot();
        invariant(
            $run['state'] === 'waiting' &&
                C\any(
                    $this->steps($name),
                    $step ==> $step['status'] === 'retrying',
                ),
            'Expected step %s to be waiting to retry in workflow %s',
            $name,
            $this->id,
        );
    }

    public function __disposeAsync(): Awaitable<void> {
        return $this->db->close();
    }
}
