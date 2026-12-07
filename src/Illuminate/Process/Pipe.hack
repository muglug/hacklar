namespace Illuminate\Process;

use namespace HH\Lib\{C, Dict};

/**
 * Processes run in turn, each reading the previous one's output, which
 * stop at the first failure. As in Laravel, the callback runs when the
 * pipe runs and adds pending processes with as() or the pending process
 * methods Laravel forwards through __call.
 */
final class Pipe {
    private dict<arraykey, PendingProcess> $pendingProcesses = dict[];

    public function __construct(
        private Factory $factory,
        private (function(Pipe): mixed) $callback,
    ) {}

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function as(string $key): PendingProcess {
        $process = $this->factory->newPendingProcess();
        $this->pendingProcesses[$key] = $process;
        return $process;
    }

    // Adds a pending process under the next integer key, as PHP's $a[] =.
    private function add(): PendingProcess {
        $next = 0;
        foreach ($this->pendingProcesses as $key => $_) {
            if ($key is int && $key >= $next) $next = $key + 1;
        }
        $process = $this->factory->newPendingProcess();
        $this->pendingProcesses[$next] = $process;
        return $process;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function command(ProcessCommand $command): PendingProcess {
        return $this->add()->command($command);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function path(string $path): PendingProcess {
        return $this->add()->path($path);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function timeout(num $timeout): PendingProcess {
        return $this->add()->timeout($timeout);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function env(dict<string, ?string> $environment): PendingProcess {
        return $this->add()->env($environment);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function quietly(): PendingProcess {
        return $this->add()->quietly();
    }

    // Runs the processes and returns the last result, or the first failed
    // one. The output callback also receives the key.
    public async function run(
        ?(function(string, string, arraykey): void) $output = null,
    ): Awaitable<\Illuminate\Contracts\Process\ProcessResult> {
        ($this->callback)($this);
        invariant(
            !C\is_empty($this->pendingProcesses),
            'Expected a process to pipe',
        );
        $run = (arraykey $key, PendingProcess $pending) ==> $pending->run(
            null,
            $output is null
                ? null
                : (string $type, string $buffer) ==>
                    $output($type, $buffer, $key),
        );
        $first = C\first_keyx($this->pendingProcesses);
        $result = await $run($first, $this->pendingProcesses[$first]);
        foreach (Dict\drop($this->pendingProcesses, 1) as $key => $pending) {
            if ($result->failed()) return $result;
            $result = await $run($key, $pending->input($result->output()));
        }
        return $result;
    }
}
