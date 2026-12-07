namespace Illuminate\Process;

use namespace HH\Lib\{C, Regex, Str, Vec};

/**
 * A process being configured, then run or started. As in Laravel, a string
 * command runs through the shell (`/bin/sh -c`) and a list of arguments
 * runs directly, each argument quoted. Timeouts are seconds and may be
 * fractional (Laravel takes an int or a CarbonInterval). The environment
 * is added to the inherited one, and a null value unsets a variable where
 * Symfony takes false. TTY mode, supportsTty, the proc_open options and
 * Macroable are not ported: HHVM's proc_open takes no TTY or options.
 */
final class PendingProcess {
    use \Illuminate\Support\Traits\Conditionable;

    public ?ProcessCommand $command = null;
    public ?string $path = null;
    public ?float $timeout = 60.0;
    public ?float $idleTimeout = null;
    public dict<string, ?string> $environment = dict[];
    public ?string $input = null;
    public bool $quietly = false;
    private dict<string, FakeProcessCallback> $fakeHandlers = dict[];

    public function __construct(private Factory $factory) {}

    public function command(ProcessCommand $command): this {
        $this->command = $command;
        return $this;
    }

    public function path(string $path): this {
        $this->path = $path;
        return $this;
    }

    // The most seconds the process may run.
    public function timeout(num $timeout): this {
        $this->timeout = (float)$timeout;
        return $this;
    }

    // The most seconds the process may go without writing output.
    public function idleTimeout(num $timeout): this {
        $this->idleTimeout = (float)$timeout;
        return $this;
    }

    public function forever(): this {
        $this->timeout = null;
        return $this;
    }

    public function env(dict<string, ?string> $environment): this {
        $this->environment = $environment;
        return $this;
    }

    public function input(?string $input): this {
        $this->input = $input;
        return $this;
    }

    public function quietly(): this {
        $this->quietly = true;
        return $this;
    }

    public async function run(
        ?ProcessCommand $command = null,
        ?(function(string, string): void) $output = null,
    ): Awaitable<\Illuminate\Contracts\Process\ProcessResult> {
        $this->command = $command ?? $this->command;
        $commandLine = $this->commandLine();
        $fake = $this->fakeFor($commandLine);
        if ($fake is nonnull) {
            $result = $this->resolveSynchronousFake($commandLine, $fake);
            $this->factory->recordIfRecording($this, $result);
            return $result;
        }
        $this->preventStray($commandLine);
        return await $this->startProcess($commandLine, $output)->wait();
    }

    public function start(
        ?ProcessCommand $command = null,
        ?(function(string, string): void) $output = null,
    ): \Illuminate\Contracts\Process\InvokedProcess {
        $this->command = $command ?? $this->command;
        $commandLine = $this->commandLine();
        $fake = $this->fakeFor($commandLine);
        if ($fake is nonnull) {
            $process =
                $this->resolveAsynchronousFake($commandLine, $output, $fake);
            $this->factory
                ->recordIfRecording($this, $process->predictProcessResult());
            return $process;
        }
        $this->preventStray($commandLine);
        return $this->startProcess($commandLine, $output);
    }

    private function preventStray(string $commandLine): void {
        if (
            $this->factory->isRecording() &&
            $this->factory->preventingStrayProcesses()
        )
            throw new \RuntimeException(
                'Attempted process ['.$commandLine.'] without a matching fake.',
            );
    }

    // The command line as Symfony renders it: a string as given, a list
    // with each argument single-quoted.
    private function commandLine(): string {
        $command = $this->command;
        invariant($command is nonnull, 'Expected a process command');
        if ($command is string) return $command;
        return Str\join(Vec\map($command, $arg ==> self::quote($arg)), ' ');
    }

    // Starts the real process: a shell script that sets the environment
    // and then execs the command (through /bin/sh -c for a string).
    private function startProcess(
        string $commandLine,
        ?(function(string, string): void) $output,
    ): InvokedProcess {
        $command = $this->command;
        if ($command is vec<_>)
            invariant(
                !C\is_empty($command) &&
                    $command[0] !== '' &&
                    !Str\starts_with($command[0], '-'),
                'Expected an executable',
            );
        else
            invariant(
                !Str\contains($commandLine, "\0"),
                'Process command contains a null byte',
            );
        $parts = vec[];
        foreach ($this->environment as $name => $value) {
            invariant(
                Regex\matches($name, re'/^[A-Za-z_][A-Za-z0-9_]*$/D'),
                'Invalid environment name',
            );
            $parts[] = $value is null
                ? 'unset '.$name
                : 'export '.$name.'='.self::quote($value);
        }
        $parts[] = $command is string
            ? 'exec /bin/sh -c '.self::quote($commandLine)
            : 'exec '.$commandLine;
        $pipes = null;
        $process = \proc_open(
            Str\join($parts, '; '),
            dict[
                0 => vec['pipe', 'r'],
                1 => vec['pipe', 'w'],
                2 => vec['pipe', 'w'],
            ],
            inout $pipes,
            $this->path ?? (\getcwd() as string),
        );
        invariant(
            $process is resource && $pipes is nonnull,
            'Cannot start process',
        );
        $input = $this->input;
        return new InvokedProcess(
            $process,
            ($pipes[0] ?? null) as resource,
            ($pipes[1] ?? null) as resource,
            ($pipes[2] ?? null) as resource,
            $commandLine,
            // Laravel passes only truthy input.
            $input is null || $input === '0' ? '' : $input,
            $this->timeout,
            $this->idleTimeout,
            $this->quietly,
            $output,
        );
    }

    private static function quote(string $arg): string {
        invariant(
            !Str\contains($arg, "\0"),
            'Process argument contains a null byte',
        );
        return \escapeshellarg($arg);
    }

    public function withFakeHandlers(
        dict<string, FakeProcessCallback> $fakeHandlers,
    ): this {
        $this->fakeHandlers = $fakeHandlers;
        return $this;
    }

    // The first fake whose pattern matches the command line.
    protected function fakeFor(string $command): ?FakeProcessCallback {
        foreach ($this->fakeHandlers as $pattern => $handler) {
            if (
                $pattern === '*' ||
                \Illuminate\Support\Str::is($pattern, $command)
            )
                return $handler;
        }
        return null;
    }

    protected function resolveSynchronousFake(
        string $command,
        FakeProcessCallback $fake,
    ): \Illuminate\Contracts\Process\ProcessResult {
        return $this->synchronousResult($command, $fake($this));
    }

    private function synchronousResult(
        string $command,
        FakeProcessResponse $result,
    ): \Illuminate\Contracts\Process\ProcessResult {
        if ($result is int)
            return (new FakeProcessResult('', $result))->withCommand($command);
        if ($result is string)
            return
                (new FakeProcessResult('', 0, $result))->withCommand($command);
        if ($result is vec<_>)
            return
                (new FakeProcessResult('', 0, $result))->withCommand($command);
        if ($result is FakeProcessResult) return $result->withCommand($command);
        if ($result is ProcessResult) return $result;
        if ($result is FakeProcessDescription)
            return $result->toProcessResult($command);
        if ($result is FakeProcessSequence)
            return $this->synchronousResult($command, self::next($result));
        throw $result;
    }

    // The sequence's next answer, as a fake response.
    private static function next(
        FakeProcessSequence $sequence,
    ): FakeProcessResponse {
        $next = $sequence->invoke();
        if ($next is string) return $next;
        if ($next is vec<_>) return $next;
        if ($next is ProcessResult) return $next;
        if ($next is FakeProcessResult) return $next;
        return $next;
    }

    protected function resolveAsynchronousFake(
        string $command,
        ?(function(string, string): void) $output,
        FakeProcessCallback $fake,
    ): FakeInvokedProcess {
        return $this->asynchronousProcess($command, $output, $fake($this));
    }

    private function asynchronousProcess(
        string $command,
        ?(function(string, string): void) $output,
        FakeProcessResponse $result,
    ): FakeInvokedProcess {
        if ($result is FakeProcessSequence)
            return $this->asynchronousProcess(
                $command,
                $output,
                self::next($result),
            );
        if ($result is FakeProcessDescription)
            return (
                new FakeInvokedProcess($command, $result)
            )->withOutputHandler($output);
        if ($result is \Throwable) throw $result;
        if ($result is int) $result = new FakeProcessResult('', $result);
        else if ($result is string || $result is vec<_>)
            $result = new FakeProcessResult('', 0, $result);
        return (
            new FakeInvokedProcess(
                $command,
                (new FakeProcessDescription())
                    ->replaceOutput($result->output())
                    ->replaceErrorOutput($result->errorOutput())
                    ->runsFor(0)
                    ->exitCode($result->exitCode() ?? 0),
            )
        )->withOutputHandler($output);
    }
}
