namespace Laravel\Workflow;

final class WorkflowToken {
    private int $reads = 0;
    private int $received = 0;
    private bool $reading = false;

    public function __construct(
        private (function(int, int, ?int): Awaitable<?string>) $read,
    ) {}

    public async function next(): Awaitable<string> {
        return (await $this->take(null)) as string;
    }

    public function nextWithin(int $seconds): Awaitable<?string> {
        return $this->take($seconds);
    }

    private async function take(?int $seconds): Awaitable<?string> {
        if ($this->reading)
            throw new \Laravel\Workflow\PermanentStepFailure(
                'Concurrent reads of a workflow token inbox',
            );
        if ($this->reads >= 1000)
            throw new \Laravel\Workflow\PermanentStepFailure(
                'Workflow token inbox reached 1000 reads',
            );
        $this->reading = true;
        try {
            $read = $this->read;
            $value =
                await $read($this->reads + 1, $this->received + 1, $seconds);
            $this->reads++;
            if ($value is nonnull) $this->received++;
            return $value;
        } finally {
            $this->reading = false;
        }
    }
}
