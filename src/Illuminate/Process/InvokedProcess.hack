namespace Illuminate\Process;

use namespace HH\Lib\{C, Math, Regex, Str, Vec};
final class InvokedProcess {
    private Awaitable<\Hacklar\ProcessResult> $completion;
    private bool $running = true;
    private bool $finished = false;
    private ?int $stopAt = null;
    private dict<int, string> $output = dict[1 => '', 2 => ''];
    private dict<int, int> $latest = dict[1 => 0, 2 => 0];
    private bool $timedOut = false;
    private ?int $pid;
    // proc_get_status reports the exit code only once, so a process that has
    // already exited when the constructor reads its pid keeps the code here.
    private ?int $earlyExitCode = null;
    public function __construct(
        private resource $process,
        resource $stdin,
        resource $stdout,
        resource $stderr,
        \Hacklar\ProcessOptions $options,
        int $timeout,
        private string $command = '',
    ) {
        $status = self::status($process);
        $pid = $status['pid'] ?? null;
        $this->pid = $pid is int ? $pid : null;
        if (($status['running'] ?? true) === false)
            $this->earlyExitCode = (int)($status['exitcode'] ?? -1);
        $this->completion =
            $this->monitor($stdin, $stdout, $stderr, $options, $timeout);
    }
    public function wait(): Awaitable<\Hacklar\ProcessResult> {
        return $this->completion;
    }
    // The command line the process runs.
    public function command(): string {
        return $this->command;
    }

    public function id(): ?int {
        return $this->pid;
    }

    public function running(): bool {
        return $this->running;
    }

    // Everything written to stdout so far.
    public function output(): string {
        return $this->output[1] ?? '';
    }

    public function errorOutput(): string {
        return $this->output[2] ?? '';
    }

    // Stdout written since the last call.
    public function latestOutput(): string {
        return $this->latest(1);
    }

    public function latestErrorOutput(): string {
        return $this->latest(2);
    }

    private function latest(int $fd): string {
        $output = $this->output[$fd] ?? '';
        $latest = Str\slice($output, $this->latest[$fd] ?? 0);
        $this->latest[$fd] = Str\length($output);
        return $latest;
    }

    // Throws once the process has been stopped for exceeding its timeout.
    public function ensureNotTimedOut(): void {
        if ($this->timedOut)
            throw new \RuntimeException(
                'The process "'.$this->command.'" exceeded the timeout.',
            );
    }

    public function signal(int $signal): bool {
        return $this->running && \proc_terminate($this->process, $signal);
    }

    public async function waitUntil(
        (function(bool, string): bool) $matches,
        ?int $timeoutMs = null,
    ): Awaitable<bool> {
        $deadline = $timeoutMs is null ? null : self::deadline($timeoutMs);
        $seen = dict[];
        while (true) {
            foreach ($this->output as $fd => $output) {
                $length = Str\length($output);
                if ($length === ($seen[$fd] ?? 0)) continue;
                if ($matches($fd === 2, $output)) return true;
                $seen[$fd] = $length;
            }
            if ($this->finished) return false;
            $remaining = $deadline is null
                ? 2000
                : Math\int_div(
                    $deadline - \clock_gettime_ns(\CLOCK_MONOTONIC),
                    1000,
                );
            if ($remaining <= 0) return false;
            await \HH\Asio\usleep(Math\minva(2000, $remaining));
        }
    }

    public function stop(
        int $graceMs = 1000,
    ): Awaitable<\Hacklar\ProcessResult> {
        $deadline = self::deadline($graceMs);
        if (!$this->finished) {
            if ($this->stopAt is null) $this->signal(\SIGTERM);
            $this->stopAt = Math\minva($this->stopAt ?? $deadline, $deadline);
        }
        return $this->completion;
    }

    private static function deadline(int $milliseconds): int {
        $now = \clock_gettime_ns(\CLOCK_MONOTONIC);
        invariant(
            $milliseconds >= 0 &&
                $milliseconds <= Math\int_div(\PHP_INT_MAX - $now, 1000000),
            'Invalid process timeout',
        );
        return $now + $milliseconds * 1000000;
    }

    private async function monitor(
        resource $in,
        resource $out,
        resource $err,
        \Hacklar\ProcessOptions $options,
        int $timeout,
    ): Awaitable<\Hacklar\ProcessResult> {
        // Yield before touching the child. Parallel starts can all run before
        // waiting, and short-lived children still have their pipes drained.
        await \HH\RescheduleWaitHandle::create(
            \HH\RescheduleWaitHandle::QUEUE_DEFAULT,
            0,
        );
        $input = $options['input'] ?? '';
        $offset = 0;
        $inputOpen = true;
        $notify = $options['output'] ?? null;
        $expired = false;
        $code = -1;
        try {
            $deadline = $timeout === 0 ? null : self::deadline($timeout);
            foreach (vec[$in, $out, $err] as $pipe)
                invariant(
                    \stream_set_blocking($pipe, false),
                    'Cannot configure process pipe',
                );
            do {
                $progress = false;
                if ($inputOpen) {
                    if ($offset === Str\length($input)) {
                        \fclose($in);
                        $inputOpen = false;
                    } else {
                        $bytes =
                            \fwrite($in, Str\slice($input, $offset, 16384));
                        if ($bytes is int && $bytes > 0) {
                            $offset += $bytes;
                            $progress = true;
                        }
                    }
                }
                foreach (dict[1 => $out, 2 => $err] as $fd => $pipe) {
                    $chunk = \fread($pipe, 32768);
                    if ($chunk is string && $chunk !== '') {
                        $this->output[$fd] = ($this->output[$fd] ?? '').$chunk;
                        if ($notify is nonnull) $notify($fd === 2, $chunk);
                        $progress = true;
                    }
                }
                if ($this->running) {
                    $status = self::status($this->process);
                    $this->running = ($status['running'] ?? false) === true;
                    if (!$this->running)
                        $code = $this->earlyExitCode ??
                            (int)($status['exitcode'] ?? -1);
                }
                if (!$this->running && \feof($out) && \feof($err)) break;
                $stop = $this->stopAt;
                if ($stop is nonnull || $deadline is nonnull) {
                    $now = \clock_gettime_ns(\CLOCK_MONOTONIC);
                    if (
                        $stop is nonnull &&
                        $now >= $stop &&
                        ($deadline is null || $stop <= $deadline)
                    ) break;
                    if ($deadline is nonnull && $now >= $deadline) {
                        $expired = true;
                        $this->timedOut = true;
                        break;
                    }
                }
                await \HH\Asio\usleep($progress ? 0 : 2000);
            } while (true);
        } finally {
            if ($this->running) \proc_terminate($this->process, \SIGKILL);
            if ($inputOpen) \fclose($in);
            \fclose($out);
            \fclose($err);
            $closed = \proc_close($this->process);
            $this->running = false;
            $this->finished = true;
            if ($code < 0) $code = $closed;
        }
        return shape(
            'code' => $expired ? 124 : $code,
            'timed_out' => $expired,
            'stdout' => $this->output[1] ?? '',
            'stderr' => $this->output[2] ?? '',
        );
    }
    private static function status(resource $process): dict<arraykey, mixed> {
        return \proc_get_status($process) as dict<_, _>;
    }
}
