namespace Illuminate\Process;

use namespace HH\Lib\{C, Math, Str};

/**
 * A started fake process that plays back a FakeProcessDescription: each
 * call to running() (and id(), signal()) hands the output handler the next
 * line, and running() reports true for the described number of iterations.
 * The waits return awaitables to share the InvokedProcess contract, but
 * finish without suspending.
 */
final class FakeInvokedProcess
    implements \Illuminate\Contracts\Process\InvokedProcess {
    private vec<int> $receivedSignals = vec[];
    private ?int $remainingRunIterations = null;
    private bool $stopped = false;
    private ?(function(string, string): void) $outputHandler = null;
    private int $nextOutputIndex = 0;
    private int $nextErrorOutputIndex = 0;

    public function __construct(
        private string $command,
        private FakeProcessDescription $process,
    ) {}

    public function id(): int {
        $this->invokeOutputHandlerWithNextLineOfOutput();
        return $this->process->processId;
    }

    public function command(): string {
        return $this->command;
    }

    public function signal(int $signal): this {
        $this->invokeOutputHandlerWithNextLineOfOutput();
        $this->receivedSignals[] = $signal;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function hasReceivedSignal(int $signal): bool {
        return C\contains($this->receivedSignals, $signal);
    }

    public function running(): bool {
        if ($this->stopped) return false;
        $this->invokeOutputHandlerWithNextLineOfOutput();
        $remaining =
            $this->remainingRunIterations ?? $this->process->runIterations;
        $this->remainingRunIterations = $remaining;
        if ($remaining === 0) {
            while (
                !$this->stopped &&
                $this->invokeOutputHandlerWithNextLineOfOutput() is nonnull
            ) {
            }
            return false;
        }
        $this->remainingRunIterations = $remaining - 1;
        return true;
    }

    // Hands the handler the next line not yet seen and returns it, or null
    // when there is no handler or no more output.
    protected function invokeOutputHandlerWithNextLineOfOutput(
    ): ?FakeProcessOutput {
        $handler = $this->outputHandler;
        if ($handler is null) return null;
        $output = $this->process->output;
        $count = C\count($output);
        for (
            $i =
                Math\minva($this->nextOutputIndex, $this->nextErrorOutputIndex);
            $i < $count;
            $i++
        ) {
            $current = $output[$i];
            if ($current['type'] === 'out' && $i >= $this->nextOutputIndex) {
                $handler('out', $current['buffer']);
                $this->nextOutputIndex = $i + 1;
                return $current;
            }
            if (
                $current['type'] === 'err' && $i >= $this->nextErrorOutputIndex
            ) {
                $handler('err', $current['buffer']);
                $this->nextErrorOutputIndex = $i + 1;
                return $current;
            }
        }
        return null;
    }

    public function output(): string {
        $this->latestOutput();
        return $this->seen('out', $this->nextOutputIndex);
    }

    public function errorOutput(): string {
        $this->latestErrorOutput();
        return $this->seen('err', $this->nextErrorOutputIndex);
    }

    private function seen(string $type, int $until): string {
        $output = '';
        for ($i = 0; $i < $until; $i++) {
            $chunk = $this->process->output[$i];
            if ($chunk['type'] === $type) $output .= $chunk['buffer'];
        }
        return Str\trim_right($output, "\n")."\n";
    }

    public function latestOutput(): string {
        $output = $this->process->output;
        $count = C\count($output);
        for ($i = $this->nextOutputIndex; $i < $count; $i++) {
            $this->nextOutputIndex = $i + 1;
            if ($output[$i]['type'] === 'out') return $output[$i]['buffer'];
        }
        return '';
    }

    public function latestErrorOutput(): string {
        $output = $this->process->output;
        $count = C\count($output);
        for ($i = $this->nextErrorOutputIndex; $i < $count; $i++) {
            $this->nextErrorOutputIndex = $i + 1;
            if ($output[$i]['type'] === 'err') return $output[$i]['buffer'];
        }
        return '';
    }

    // A fake process never times out.
    public function ensureNotTimedOut(): void {}

    public async function wait(
        ?(function(string, string): void) $output = null,
    ): Awaitable<\Illuminate\Contracts\Process\ProcessResult> {
        $this->outputHandler = $output ?? $this->outputHandler;
        if ($this->outputHandler is null) {
            $this->remainingRunIterations = 0;
            return $this->predictProcessResult();
        }
        while ($this->invokeOutputHandlerWithNextLineOfOutput() is nonnull) {
        }
        $this->remainingRunIterations = 0;
        return $this->process->toProcessResult($this->command);
    }

    public async function waitUntil(
        ?(function(string, string): bool) $output = null,
    ): Awaitable<\Illuminate\Contracts\Process\ProcessResult> {
        $shouldStop = new \HH\Lib\Ref(false);
        if ($output is nonnull)
            $this->outputHandler = (string $type, string $buffer) ==> {
                $shouldStop->value = $output($type, $buffer);
            };
        if ($this->outputHandler is null) {
            $this->remainingRunIterations = 0;
            return $this->predictProcessResult();
        }
        while ($this->running() && !$shouldStop->value) {
        }
        $this->remainingRunIterations = 0;
        return $this->process->toProcessResult($this->command);
    }

    public async function stop(
        float $_timeout = 10.0,
        ?int $_signal = null,
    ): Awaitable<int> {
        $this->stopped = true;
        $this->remainingRunIterations = 0;
        return $this->process->exitCode;
    }

    // The result the process will finish with.
    public function predictProcessResult(): FakeProcessResult {
        return $this->process->toProcessResult($this->command);
    }

    public function withOutputHandler(
        ?(function(string, string): void) $outputHandler,
    ): this {
        $this->outputHandler = $outputHandler;
        return $this;
    }
}
