namespace Illuminate\Process;

use namespace HH\Lib\{Math, Str};
use type Illuminate\Process\Exceptions\ProcessTimedOutException;

/**
 * A running process. Laravel wraps a Symfony process that blocks while it
 * waits; HHVM drains the pipes from an async monitor started with the
 * process, so other work (and other processes in a pool) keep running,
 * and wait, waitUntil and stop return awaitables. The monitor enforces the
 * timeout and idle timeout as the process runs; Symfony checks them while
 * waiting.
 */
final class InvokedProcess
    implements \Illuminate\Contracts\Process\InvokedProcess {
    private Awaitable<void> $completion;
    private bool $running = true;
    private bool $finished = false;
    private ?int $exitCode = null;
    private ?int $stopAt = null;
    private int $killSignal = \SIGKILL;
    private dict<string, string> $output = dict['out' => '', 'err' => ''];
    private dict<string, int> $latest = dict['out' => 0, 'err' => 0];
    private ?bool $timedOutIdle = null;
    private ?int $pid;
    private int $deadline;
    private int $lastOutputAt;

    public function __construct(
        private resource $process,
        private resource $stdin,
        private resource $stdout,
        private resource $stderr,
        private string $command,
        private string $input,
        private ?float $timeout,
        private ?float $idleTimeout,
        private bool $quietly,
        private ?(function(string, string): void) $outputHandler,
    ) {
        foreach (vec[$stdin, $stdout, $stderr] as $pipe)
            invariant(
                \stream_set_blocking($pipe, false),
                'Cannot configure process pipe',
            );
        $now = \clock_gettime_ns(\CLOCK_MONOTONIC);
        $this->deadline =
            $timeout is null ? 0 : $now + self::nanoseconds($timeout);
        $this->lastOutputAt = $now;
        $status = self::status($process);
        $pid = $status['pid'] ?? null;
        $this->pid = $pid is int ? $pid : null;
        if (($status['running'] ?? true) === false) {
            $this->running = false;
            $this->exitCode = self::exitCodeOf($status);
        }
        $this->completion = $this->monitor();
    }

    public function id(): ?int {
        return $this->pid;
    }

    public function command(): string {
        return $this->command;
    }

    public function signal(int $signal): this {
        if (!$this->running())
            throw new \LogicException(
                'Cannot send signal on a non running process.',
            );
        \proc_terminate($this->process, $signal);
        return $this;
    }

    public function running(): bool {
        if ($this->finished) return false;
        $this->updateStatus();
        return $this->running;
    }

    public function output(): string {
        $this->readPipes();
        return $this->output['out'] ?? '';
    }

    public function errorOutput(): string {
        $this->readPipes();
        return $this->output['err'] ?? '';
    }

    // Standard output written since the last call.
    public function latestOutput(): string {
        $this->readPipes();
        return $this->latest('out');
    }

    public function latestErrorOutput(): string {
        $this->readPipes();
        return $this->latest('err');
    }

    private function latest(string $type): string {
        $output = $this->output[$type] ?? '';
        $latest = Str\slice($output, $this->latest[$type] ?? 0);
        $this->latest[$type] = Str\length($output);
        return $latest;
    }

    // Throws once the process has run past its timeout or idle timeout,
    // stopping it if the monitor has not yet.
    public function ensureNotTimedOut(): void {
        if ($this->timedOutIdle is null && !$this->finished) {
            $this->checkTimeout(\clock_gettime_ns(\CLOCK_MONOTONIC));
            if ($this->timedOutIdle is nonnull)
                \proc_terminate($this->process, \SIGKILL);
        }
        $this->throwIfTimedOut();
    }

    public async function wait(
        ?(function(string, string): void) $output = null,
    ): Awaitable<\Illuminate\Contracts\Process\ProcessResult> {
        if ($output is nonnull) $this->outputHandler = $output;
        await $this->completion;
        $this->throwIfTimedOut();
        return $this->result();
    }

    // Waits until the callback, given each new chunk of output, returns
    // true, or the process exits. The process may still be running.
    public async function waitUntil(
        ?(function(string, string): bool) $output = null,
    ): Awaitable<\Illuminate\Contracts\Process\ProcessResult> {
        $ready = new \HH\Lib\Ref(false);
        $previous = $this->outputHandler;
        if ($output is nonnull)
            $this->outputHandler = (string $type, string $buffer) ==> {
                if ($output($type, $buffer)) $ready->value = true;
            };
        try {
            while (!$ready->value && !$this->finished)
                await \HH\Asio\usleep(1000);
        } finally {
            $this->outputHandler = $previous;
        }
        $this->throwIfTimedOut();
        return $this->result();
    }

    public async function stop(
        float $timeout = 10.0,
        ?int $signal = null,
    ): Awaitable<?int> {
        if (!$this->finished) {
            $deadline = \clock_gettime_ns(\CLOCK_MONOTONIC) +
                self::nanoseconds($timeout);
            if ($this->stopAt is null && $this->running())
                \proc_terminate($this->process, \SIGTERM);
            $this->stopAt = Math\minva($this->stopAt ?? $deadline, $deadline);
            $this->killSignal = $signal ?? \SIGKILL;
        }
        await $this->completion;
        return $this->exitCode;
    }

    private function result(): ProcessResult {
        return new ProcessResult(
            $this->command,
            $this->exitCode,
            $this->output['out'] ?? '',
            $this->output['err'] ?? '',
        );
    }

    private function throwIfTimedOut(): void {
        $idle = $this->timedOutIdle;
        if ($idle is null) return;
        throw ProcessTimedOutException::make(
            $idle,
            ($idle ? $this->idleTimeout : $this->timeout) ?? 0.0,
            $this->result(),
        );
    }

    private static function nanoseconds(float $seconds): int {
        invariant(
            $seconds >= 0.0 && $seconds <= 1.0e9,
            'Invalid process timeout',
        );
        return (int)($seconds * 1.0e9);
    }

    // Records a timeout that has passed; true when the process timed out.
    private function checkTimeout(int $now): bool {
        if ($this->deadline > 0 && $now >= $this->deadline) {
            $this->timedOutIdle = false;
            return true;
        }
        $idle = $this->idleTimeout;
        if (
            $idle is nonnull &&
            $now - $this->lastOutputAt >= self::nanoseconds($idle)
        ) {
            $this->timedOutIdle = true;
            return true;
        }
        return false;
    }

    // proc_get_status reports the exit code only once, so it is kept the
    // first time the process is seen to have exited.
    private function updateStatus(): void {
        if (!$this->running) return;
        $status = self::status($this->process);
        $this->running = ($status['running'] ?? false) === true;
        if (!$this->running) $this->exitCode = self::exitCodeOf($status);
    }

    // A signalled process exits with 128 plus the signal, as Symfony and
    // shells report it.
    private static function exitCodeOf(dict<arraykey, mixed> $status): ?int {
        if (($status['signaled'] ?? false) === true)
            return 128 + (int)($status['termsig'] ?? 0);
        $code = (int)($status['exitcode'] ?? -1);
        return $code < 0 ? null : $code;
    }

    // Reads what the process has written so far; true if anything came.
    private function readPipes(): bool {
        if ($this->finished) return false;
        $progress = false;
        foreach (
            dict['out' => $this->stdout, 'err' => $this->stderr] as
                $type => $pipe
        ) {
            $chunk = \fread($pipe, 32768);
            if ($chunk is string && $chunk !== '') {
                $progress = true;
                $this->lastOutputAt = \clock_gettime_ns(\CLOCK_MONOTONIC);
                if (!$this->quietly)
                    $this->output[$type] = ($this->output[$type] ?? '').$chunk;
                $handler = $this->outputHandler;
                if ($handler is nonnull) $handler($type, $chunk);
            }
        }
        return $progress;
    }

    private async function monitor(): Awaitable<void> {
        // Yield before touching the child, so callers can attach output
        // handlers and parallel starts all run before any waiting.
        await \HH\RescheduleWaitHandle::create(
            \HH\RescheduleWaitHandle::QUEUE_DEFAULT,
            0,
        );
        $input = $this->input;
        $offset = 0;
        $inputOpen = true;
        try {
            do {
                $progress = false;
                if ($inputOpen) {
                    if ($offset === Str\length($input)) {
                        \fclose($this->stdin);
                        $inputOpen = false;
                    } else {
                        $bytes = \fwrite(
                            $this->stdin,
                            Str\slice($input, $offset, 16384),
                        );
                        if ($bytes is int && $bytes > 0) {
                            $offset += $bytes;
                            $progress = true;
                        }
                    }
                }
                if ($this->readPipes()) $progress = true;
                $this->updateStatus();
                if (
                    !$this->running &&
                    \feof($this->stdout) &&
                    \feof($this->stderr)
                ) break;
                $now = \clock_gettime_ns(\CLOCK_MONOTONIC);
                $stop = $this->stopAt;
                if ($stop is nonnull && $now >= $stop) break;
                if ($this->timedOutIdle is nonnull || $this->checkTimeout($now))
                    break;
                await \HH\Asio\usleep($progress ? 0 : 2000);
            } while (true);
        } finally {
            if ($this->running) {
                \proc_terminate(
                    $this->process,
                    $this->timedOutIdle is null ? $this->killSignal : \SIGKILL,
                );
                // proc_close does not report the signal, so wait briefly
                // for the status that does.
                for (
                    $attempt = 0;
                    $attempt < 200 && $this->running;
                    $attempt++
                ) {
                    $this->updateStatus();
                    if ($this->running) \usleep(1000);
                }
            }
            if ($inputOpen) \fclose($this->stdin);
            \fclose($this->stdout);
            \fclose($this->stderr);
            $closed = \proc_close($this->process);
            $this->running = false;
            $this->finished = true;
            if ($this->exitCode is null && $closed >= 0)
                $this->exitCode = $closed;
        }
    }

    private static function status(resource $process): dict<arraykey, mixed> {
        return \proc_get_status($process) as dict<_, _>;
    }
}
