namespace Illuminate\Process;

/**
 * Processes to start together. As in Laravel, the callback runs when the
 * pool starts and adds pending processes with as(), or with the pending
 * process methods (command, path, env and so on), which Laravel forwards
 * through __call and are written out here. Each returns the new pending
 * process, added under the next integer key.
 */
final class Pool {
    private dict<arraykey, PendingProcess> $pendingProcesses = dict[];

    public function __construct(
        private Factory $factory,
        private (function(Pool): mixed) $callback,
    ) {}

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

    public function path(string $path): PendingProcess {
        return $this->add()->path($path);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function timeout(num $timeout): PendingProcess {
        return $this->add()->timeout($timeout);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function idleTimeout(num $timeout): PendingProcess {
        return $this->add()->idleTimeout($timeout);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function forever(): PendingProcess {
        return $this->add()->forever();
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function env(dict<string, ?string> $environment): PendingProcess {
        return $this->add()->env($environment);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function input(?string $input): PendingProcess {
        return $this->add()->input($input);
    }

    public function quietly(): PendingProcess {
        return $this->add()->quietly();
    }

    // Starts every process; the output callback also receives the key.
    public function start(
        ?(function(string, string, arraykey): void) $output = null,
    ): InvokedProcessPool {
        ($this->callback)($this);
        $invoked = dict[];
        foreach ($this->pendingProcesses as $key => $pending) {
            $invoked[$key] = $pending->start(
                null,
                $output is null
                    ? null
                    : (string $type, string $buffer) ==>
                        $output($type, $buffer, $key),
            );
        }
        return new InvokedProcessPool($invoked);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function run(): Awaitable<ProcessPoolResults> {
        return $this->wait();
    }

    public function wait(): Awaitable<ProcessPoolResults> {
        return $this->start()->wait();
    }
}
