namespace Illuminate\Process;

use namespace HH\Lib\{C, Dict};

final class InvokedProcessPool {
    public function __construct(
        private dict<arraykey, InvokedProcess> $invokedProcesses,
    ) {}

    // Sends the signal to every running process and returns those it reached.
    public function signal(int $signal): dict<arraykey, InvokedProcess> {
        return Dict\filter(
            $this->running(),
            $process ==> $process->signal($signal),
        );
    }

    // Laravel takes the grace period in seconds; here it is milliseconds.
    public function stop(int $graceMs = 10000): Awaitable<ProcessPoolResults> {
        return $this->collectResults($process ==> $process->stop($graceMs));
    }

    public function running(): dict<arraykey, InvokedProcess> {
        return Dict\filter(
            $this->invokedProcesses,
            $process ==> $process->running(),
        );
    }

    public function wait(): Awaitable<ProcessPoolResults> {
        return $this->collectResults($process ==> $process->wait());
    }

    public function count(): int {
        return C\count($this->invokedProcesses);
    }

    public function getIterator(): \HH\KeyedIterator<arraykey, InvokedProcess> {
        foreach ($this->invokedProcesses as $key => $process)
            yield $key => $process;
    }

    private async function collectResults(
        (function(InvokedProcess): Awaitable<\Hacklar\ProcessResult>) $finish,
    ): Awaitable<ProcessPoolResults> {
        return new ProcessPoolResults(
            await Dict\map_async($this->invokedProcesses, $finish),
        );
    }
}
