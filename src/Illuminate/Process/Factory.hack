namespace Illuminate\Process;

use namespace HH\Lib\{C, Vec};

// Laravel's array|string command: a string runs through the shell, a list
// of arguments runs directly.
case type ProcessCommand = string | vec<string>;

// What a fake answers with: an exit code, output (a string or lines), a
// result (either final class, since an interface could overlap Throwable
// in a case type), a description, a sequence to take the next answer from, or an
// exception to throw.
case type FakeProcessResponse = int
    | string
    | vec<string>
    | ProcessResult
    | FakeProcessResult
    | FakeProcessDescription
    | FakeProcessSequence
    | \Throwable;

// A fake callback, given the pending process (Laravel's Closure handler).
type FakeProcessCallback = (function(PendingProcess): FakeProcessResponse);

// One handler in fake()'s pattern map: an answer, or a callback for one.
case type FakeProcessHandler = int
    | string
    | vec<string>
    | ProcessResult
    | FakeProcessResult
    | FakeProcessDescription
    | FakeProcessSequence
    | \Throwable
    | FakeProcessCallback;

// fake()'s argument: nothing (every process succeeds), one callback for
// every command, or handlers by command pattern (an int key means '*').
case type ProcessFakes = null
    | FakeProcessCallback
    | dict<arraykey, FakeProcessHandler>;

// What the assertions match: the command as it was given (a string or
// argument list), or a callback given the pending process and its result.
case type ProcessExpectation = string
    | vec<string>
    | (function(
        PendingProcess,
        \Illuminate\Contracts\Process\ProcessResult,
    ): bool);

// pipe()'s argument: the commands, or a callback that adds them.
case type ProcessPipeline = vec<ProcessCommand> | (function(Pipe): mixed);

/**
 * Runs processes, or fakes them in tests, as Laravel's Factory does.
 * Laravel forwards the pending process methods through __call; here
 * command, path, timeout, idleTimeout, forever, env, input, quietly, run
 * and start are written out. Running is asynchronous (see InvokedProcess).
 * Assertion failures are invariant violations, as PHPUnit is not here.
 * Macroable is not ported.
 */
final class Factory {
    private bool $recording = false;
    private vec<(PendingProcess, \Illuminate\Contracts\Process\ProcessResult)>
        $recorded = vec[];
    private dict<string, FakeProcessCallback> $fakeHandlers = dict[];
    private bool $preventStrayProcesses = false;

    // A fake result. Output may be a string or a list of lines.
    public function result(
        ProcessOutput $output = '',
        ProcessOutput $errorOutput = '',
        int $exitCode = 0,
    ): FakeProcessResult {
        return new FakeProcessResult('', $exitCode, $output, $errorOutput);
    }

    public function describe(): FakeProcessDescription {
        return new FakeProcessDescription();
    }

    public function sequence(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        vec<FakeProcessSequenceItem> $processes = vec[],
    ): FakeProcessSequence {
        return new FakeProcessSequence($processes);
    }

    // Starts faking and recording. With no argument every process succeeds
    // with no output; a callback answers every process (replacing earlier
    // fakes); a map adds handlers by command pattern.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function fake(ProcessFakes $callback = null): this {
        $this->recording = true;
        if ($callback is null) {
            $this->fakeHandlers = dict['*' => $_ ==> new FakeProcessResult()];
            return $this;
        }
        if ($callback is dict<_, _>) {
            foreach ($callback as $command => $handler)
                $this->fakeHandlers[$command is int ? '*' : $command] =
                    self::handler($handler);
            return $this;
        }
        $this->fakeHandlers = dict['*' => $callback];
        return $this;
    }

    private static function handler(
        FakeProcessHandler $handler,
    ): FakeProcessCallback {
        if ($handler is int) return $_ ==> $handler;
        if ($handler is string) return $_ ==> $handler;
        if ($handler is vec<_>) return $_ ==> $handler;
        if ($handler is ProcessResult) return $_ ==> $handler;
        if ($handler is FakeProcessResult) return $_ ==> $handler;
        if ($handler is FakeProcessDescription) return $_ ==> $handler;
        if ($handler is FakeProcessSequence) return $_ ==> $handler;
        if ($handler is \Throwable) return $_ ==> $handler;
        return $handler;
    }

    public function isRecording(): bool {
        return $this->recording;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function recordIfRecording(
        PendingProcess $process,
        \Illuminate\Contracts\Process\ProcessResult $result,
    ): this {
        if ($this->isRecording()) $this->record($process, $result);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function record(
        PendingProcess $process,
        \Illuminate\Contracts\Process\ProcessResult $result,
    ): this {
        $this->recorded[] = tuple($process, $result);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function preventStrayProcesses(bool $prevent = true): this {
        $this->preventStrayProcesses = $prevent;
        return $this;
    }

    public function preventingStrayProcesses(): bool {
        return $this->preventStrayProcesses;
    }

    private static function matches(
        ProcessExpectation $callback,
        PendingProcess $process,
        \Illuminate\Contracts\Process\ProcessResult $result,
    ): bool {
        if ($callback is string) return $process->command === $callback;
        if ($callback is vec<_>) return $process->command === $callback;
        return $callback($process, $result);
    }

    private function ranCount(ProcessExpectation $callback): int {
        return C\count(Vec\filter(
            $this->recorded,
            $pair ==> self::matches($callback, $pair[0], $pair[1]),
        ));
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function assertRan(ProcessExpectation $callback): this {
        invariant(
            $this->ranCount($callback) > 0,
            'An expected process was not invoked.',
        );
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function assertRanTimes(
        ProcessExpectation $callback,
        int $times = 1,
    ): this {
        $count = $this->ranCount($callback);
        invariant(
            $count === $times,
            'An expected process ran %d times instead of %d times.',
            $count,
            $times,
        );
        return $this;
    }

    // Each expectation must match the process recorded at its position.
    public function assertRanInOrder(vec<ProcessExpectation> $callbacks): this {
        $this->assertRanCount(C\count($callbacks));
        foreach ($callbacks as $index => $callback) {
            list($process, $result) = $this->recorded[$index];
            invariant(
                self::matches($callback, $process, $result),
                'An expected process (#%d) was not invoked.',
                $index + 1,
            );
        }
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    protected function assertRanCount(int $count): this {
        invariant(
            C\count($this->recorded) === $count,
            'Failed asserting that actual size %d matches expected size %d.',
            C\count($this->recorded),
            $count,
        );
        return $this;
    }

    public function assertNotRan(ProcessExpectation $callback): this {
        invariant(
            $this->ranCount($callback) === 0,
            'An unexpected process was invoked.',
        );
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function assertDidntRun(ProcessExpectation $callback): this {
        return $this->assertNotRan($callback);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function assertNothingRan(): this {
        invariant(
            C\is_empty($this->recorded),
            'An unexpected process was invoked.',
        );
        return $this;
    }

    public function pool((function(Pool): mixed) $callback): Pool {
        return new Pool($this, $callback);
    }

    // Runs the commands in turn, each reading the previous one's output,
    // and returns the last result (or the first that failed).
    public function pipe(
        ProcessPipeline $callback,
        ?(function(string, string, arraykey): void) $output = null,
    ): Awaitable<\Illuminate\Contracts\Process\ProcessResult> {
        if ($callback is vec<_>) {
            $commands = $callback;
            $callback = (Pipe $pipe) ==> {
                foreach ($commands as $command)
                    $pipe->command($command);
            };
        }
        return (new Pipe($this, $callback))->run($output);
    }

    // Starts the pool's processes and waits for all of them.
    public function concurrently(
        (function(Pool): mixed) $callback,
        ?(function(string, string, arraykey): void) $output = null,
    ): Awaitable<ProcessPoolResults> {
        return (new Pool($this, $callback))->start($output)->wait();
    }

    public function newPendingProcess(): PendingProcess {
        return
            (new PendingProcess($this))->withFakeHandlers($this->fakeHandlers);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function command(ProcessCommand $command): PendingProcess {
        return $this->newPendingProcess()->command($command);
    }

    public function path(string $path): PendingProcess {
        return $this->newPendingProcess()->path($path);
    }

    public function timeout(num $timeout): PendingProcess {
        return $this->newPendingProcess()->timeout($timeout);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function idleTimeout(num $timeout): PendingProcess {
        return $this->newPendingProcess()->idleTimeout($timeout);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function forever(): PendingProcess {
        return $this->newPendingProcess()->forever();
    }

    public function env(dict<string, ?string> $environment): PendingProcess {
        return $this->newPendingProcess()->env($environment);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function input(?string $input): PendingProcess {
        return $this->newPendingProcess()->input($input);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function quietly(): PendingProcess {
        return $this->newPendingProcess()->quietly();
    }

    public function run(
        ?ProcessCommand $command = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(string, string): void) $output = null,
    ): Awaitable<\Illuminate\Contracts\Process\ProcessResult> {
        return $this->newPendingProcess()->run($command, $output);
    }

    public function start(
        ?ProcessCommand $command = null,
        ?(function(string, string): void) $output = null,
    ): \Illuminate\Contracts\Process\InvokedProcess {
        return $this->newPendingProcess()->start($command, $output);
    }
}
