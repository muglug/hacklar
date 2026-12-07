namespace Illuminate\Process;

use namespace HH\Lib\{C, Dict, Math, Regex, Str, Vec};
// A fake answers a command, or returns null to leave it to later fakes.
type ProcessFake = (function(
    vec<string>,
    \Hacklar\ProcessOptions,
): ?\Hacklar\ProcessResult);

// Matches a recorded command and its result in assertions.
type ProcessMatcher = (function(vec<string>, \Hacklar\ProcessResult): bool);

type ProcessRecord = shape(
    'command' => vec<string>,
    'options' => \Hacklar\ProcessOptions,
    'result' => \Hacklar\ProcessResult,
);

/**
 * Runs processes, or fakes them in tests. Laravel's fake takes a closure
 * or a pattern map; here fakes are typed callbacks tried in order, and
 * assertions take a matcher over the command and its result. Laravel's
 * pipe() and concurrently() take a callback that builds the commands; here
 * they take the commands themselves.
 */
final class Factory implements \Hacklar\ProcessRunner {
    private ?vec<ProcessFake> $fakes = null;
    private bool $recording = false;
    private vec<ProcessRecord> $recorded = vec[];
    private bool $preventStrayProcesses = false;

    public async function run(
        vec<string> $argv,
        \Hacklar\ProcessOptions $options = shape(),
    ): Awaitable<\Hacklar\ProcessResult> {
        $fakes = $this->fakes;
        $result = null;
        if ($fakes is nonnull) {
            foreach ($fakes as $fake) {
                $result = $fake($argv, $options);
                if ($result is nonnull) break;
            }
            if ($result is null && $this->preventStrayProcesses)
                throw new \RuntimeException(
                    'Attempted process ['.
                    Str\join($argv, ' ').
                    '] without a matching fake.',
                );
        }
        if ($result is null)
            $result = await $this->start($argv, $options)->wait();
        $this->recordIfRecording($argv, $options, $result);
        return $result;
    }

    public function result(
        string $output = '',
        string $errorOutput = '',
        int $exitCode = 0,
    ): \Hacklar\ProcessResult {
        return shape(
            'code' => $exitCode,
            'stdout' => $output,
            'stderr' => $errorOutput,
            'timed_out' => false,
        );
    }

    // A fake that answers every command with the results in turn, then
    // throws OutOfBoundsException once they run out.
    public function sequence(
        vec<\Hacklar\ProcessResult> $processes = vec[],
    ): ProcessFake {
        $next = new \HH\Lib\Ref(0);
        return ($_command, $_options) ==> {
            $result = $processes[$next->value] ?? null;
            if ($result is null)
                throw new \OutOfBoundsException(
                    'A process was invoked, but the process result sequence is empty.',
                );
            $next->value++;
            return $result;
        };
    }

    // Starts faking and recording. With no callback every command
    // succeeds with no output.
    public function fake(?ProcessFake $callback = null): this {
        $this->recording = true;
        $fakes = $this->fakes ?? vec[];
        $fakes[] = $callback ?? (($_command, $_options) ==> $this->result());
        $this->fakes = $fakes;
        return $this;
    }

    public function isRecording(): bool {
        return $this->recording;
    }

    public function recordIfRecording(
        vec<string> $process,
        \Hacklar\ProcessOptions $options,
        \Hacklar\ProcessResult $result,
    ): this {
        return $this->recording
            ? $this->record($process, $options, $result)
            : $this;
    }

    public function record(
        vec<string> $process,
        \Hacklar\ProcessOptions $options,
        \Hacklar\ProcessResult $result,
    ): this {
        $this->recorded[] = shape(
            'command' => $process,
            'options' => $options,
            'result' => $result,
        );
        return $this;
    }

    public function recorded(): vec<ProcessRecord> {
        return $this->recorded;
    }

    public function preventStrayProcesses(bool $prevent = true): this {
        $this->preventStrayProcesses = $prevent;
        return $this;
    }

    public function preventingStrayProcesses(): bool {
        return $this->preventStrayProcesses;
    }

    private function ranCount(ProcessMatcher $callback): int {
        return C\count(Vec\filter(
            $this->recorded,
            $record ==> $callback($record['command'], $record['result']),
        ));
    }

    public function assertRan(ProcessMatcher $callback): this {
        invariant(
            $this->ranCount($callback) > 0,
            'An expected process was not invoked.',
        );
        return $this;
    }

    public function assertRanTimes(
        ProcessMatcher $callback,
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

    // Each matcher must match the recorded process at its position.
    public function assertRanInOrder(vec<ProcessMatcher> $callbacks): this {
        $this->assertRanCount(C\count($callbacks));
        foreach ($callbacks as $index => $callback) {
            $record = $this->recorded[$index];
            invariant(
                $callback($record['command'], $record['result']),
                'The process at position %d was not the expected one.',
                $index,
            );
        }
        return $this;
    }

    protected function assertRanCount(int $count): void {
        invariant(
            C\count($this->recorded) === $count,
            'Expected %d processes to run, %d ran.',
            $count,
            C\count($this->recorded),
        );
    }

    public function assertNotRan(ProcessMatcher $callback): this {
        invariant(
            $this->ranCount($callback) === 0,
            'An unexpected process was invoked.',
        );
        return $this;
    }

    public function assertDidntRun(ProcessMatcher $callback): this {
        return $this->assertNotRan($callback);
    }

    public function assertNothingRan(): this {
        $this->assertRanCount(0);
        return $this;
    }

    // Runs the commands in order, each reading the previous one's output,
    // and returns the last result.
    public async function pipe(
        vec<vec<string>> $callback,
        ?(function(bool, string): void) $output = null,
    ): Awaitable<\Hacklar\ProcessResult> {
        invariant(!C\is_empty($callback), 'Expected a command to pipe');
        $result = null;
        foreach ($callback as $command) {
            $options = shape();
            if ($result is nonnull) $options['input'] = $result['stdout'];
            if ($output is nonnull) $options['output'] = $output;
            $result = await $this->run($command, $options);
        }
        invariant($result is nonnull, 'Expected a piped result');
        return $result;
    }

    public function newPendingProcess(): PendingProcess {
        return new PendingProcess($this);
    }

    public function pool((function(Pool): void) $callback): Pool {
        return new Pool($this, $callback);
    }

    // Runs the commands at the same time and returns their results by key.
    public function concurrently<Tk as arraykey>(
        dict<Tk, vec<string>> $callback,
        ?(function(Tk, bool, string): void) $output = null,
    ): Awaitable<dict<Tk, \Hacklar\ProcessResult>> {
        return Dict\map_with_key_async(
            $callback,
            ($key, $command) ==> $this->run(
                $command,
                $output is null
                    ? shape()
                    : shape(
                        'output' => (bool $error, string $chunk) ==>
                            $output($key, $error, $chunk),
                    ),
            ),
        );
    }

    public function start(
        vec<string> $argv,
        \Hacklar\ProcessOptions $options = shape(),
    ): \Illuminate\Process\InvokedProcess {
        invariant(
            !C\is_empty($argv) &&
                $argv[0] !== '' &&
                !Str\starts_with($argv[0], '-'),
            'Expected an executable',
        );
        $parts = vec[];
        foreach ($options['env'] ?? dict[] as $name => $value) {
            invariant(
                Regex\matches($name, re'/^[A-Za-z_][A-Za-z0-9_]*$/D'),
                'Invalid environment name',
            );
            $parts[] = $value is null
                ? 'unset '.$name
                : 'export '.$name.'='.self::quote($value);
        }
        $parts[] =
            'exec '.Str\join(Vec\map($argv, $arg ==> self::quote($arg)), ' ');
        $timeout = $options['timeout_ms'] ?? 60000;
        invariant($timeout >= 0, 'Invalid process timeout');
        $pipes = null;
        $process = \proc_open(
            Str\join($parts, '; '),
            dict[
                0 => vec['pipe', 'r'],
                1 => vec['pipe', 'w'],
                2 => vec['pipe', 'w'],
            ],
            inout $pipes,
            $options['cwd'] ?? null,
        );
        invariant(
            $process is resource && $pipes is nonnull,
            'Cannot start process',
        );
        return new \Illuminate\Process\InvokedProcess(
            $process,
            ($pipes[0] ?? null) as resource,
            ($pipes[1] ?? null) as resource,
            ($pipes[2] ?? null) as resource,
            $options,
            $timeout,
            Str\join(Vec\map($argv, $arg ==> self::quote($arg)), ' '),
        );
    }
    private static function quote(string $arg): string {
        invariant(
            !Str\contains($arg, "\0"),
            'Process argument contains a null byte',
        );
        return \escapeshellarg($arg);
    }
}
