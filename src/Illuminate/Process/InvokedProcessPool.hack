namespace Illuminate\Process;

use namespace HH\Lib\{C, Dict, Vec};

final class InvokedProcessPool
    implements
        \Countable,
        \IteratorAggregate<\Illuminate\Contracts\Process\InvokedProcess> {
    public function __construct(
        private dict<arraykey, \Illuminate\Contracts\Process\InvokedProcess>
            $invokedProcesses,
    ) {}

    // Signals each running process and returns those it signalled.
    public function signal(int $signal): \Illuminate\Support\Collection<
        int,
        \Illuminate\Contracts\Process\InvokedProcess,
    > {
        $running = $this->running();
        foreach ($running as $process)
            $process->signal($signal);
        return $running;
    }

    // Stops each running process and returns those it stopped.
    public async function stop(
        float $timeout = 10.0,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?int $signal = null,
    ): Awaitable<\Illuminate\Support\Collection<
        int,
        \Illuminate\Contracts\Process\InvokedProcess,
    >> {
        $running = $this->running();
        await Vec\map_async(
            $running->all(),
            $process ==> $process->stop($timeout, $signal),
        );
        return $running;
    }

    public function running(): \Illuminate\Support\Collection<
        int,
        \Illuminate\Contracts\Process\InvokedProcess,
    > {
        return new \Illuminate\Support\Collection(Vec\filter(
            $this->invokedProcesses,
            $process ==> $process->running(),
        ));
    }

    // Waits for every process; they keep running concurrently.
    public async function wait(): Awaitable<ProcessPoolResults> {
        return new ProcessPoolResults(await Dict\map_async(
            $this->invokedProcesses,
            $process ==> $process->wait(),
        ));
    }

    public function count(): int {
        return C\count($this->invokedProcesses);
    }

    public function getIterator(): \HH\KeyedIterator<
        arraykey,
        \Illuminate\Contracts\Process\InvokedProcess,
    > {
        foreach ($this->invokedProcesses as $key => $process)
            yield $key => $process;
    }
}
