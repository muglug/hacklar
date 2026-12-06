namespace Lara;

use namespace HH\Lib\{C, Math, Regex, Str, Vec};

type ProcessOptions = shape(
  ?'cwd' => string,
  ?'env' => dict<string, ?string>,
  ?'input' => string,
  ?'timeout_ms' => int,
  ?'output' => (function(bool, string): void),
);
type ProcessResult = shape(
  'code' => int,
  'stdout' => string,
  'stderr' => string,
  'timed_out' => bool,
);

interface ProcessRunner {
  public function run(
    vec<string> $argv,
    ProcessOptions $options = shape(),
  ): Awaitable<ProcessResult>;
}

final class Processes implements ProcessRunner {
  public function run(
    vec<string> $argv,
    ProcessOptions $options = shape(),
  ): Awaitable<ProcessResult> {
    return $this->start($argv, $options)->wait();
  }

  public function start(
    vec<string> $argv,
    ProcessOptions $options = shape(),
  ): RunningProcess {
    invariant(
      !C\is_empty($argv) && $argv[0] !== '' && !Str\starts_with($argv[0], '-'),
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
      dict[0 => vec['pipe', 'r'], 1 => vec['pipe', 'w'], 2 => vec['pipe', 'w']],
      inout $pipes,
      $options['cwd'] ?? null,
    );
    invariant(
      $process is resource && $pipes is nonnull,
      'Cannot start process',
    );
    return new RunningProcess(
      $process,
      ($pipes[0] ?? null) as resource,
      ($pipes[1] ?? null) as resource,
      ($pipes[2] ?? null) as resource,
      $options,
      $timeout,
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

final class RunningProcess {
  private Awaitable<ProcessResult> $completion;
  private bool $running = true;
  private bool $finished = false;
  private ?int $stopAt = null;
  private dict<int, string> $output = dict[1 => '', 2 => ''];
  public function __construct(
    private resource $process,
    resource $stdin,
    resource $stdout,
    resource $stderr,
    ProcessOptions $options,
    int $timeout,
  ) {
    $this->completion =
      $this->monitor($stdin, $stdout, $stderr, $options, $timeout);
  }
  public function wait(): Awaitable<ProcessResult> {
    return $this->completion;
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
        : Math\int_div($deadline - \clock_gettime_ns(\CLOCK_MONOTONIC), 1000);
      if ($remaining <= 0) return false;
      await \HH\Asio\usleep(Math\minva(2000, $remaining));
    }
  }

  public function stop(int $graceMs = 1000): Awaitable<ProcessResult> {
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
    ProcessOptions $options,
    int $timeout,
  ): Awaitable<ProcessResult> {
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
            $bytes = \fwrite($in, Str\slice($input, $offset, 16384));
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
          if (!$this->running) $code = (int)($status['exitcode'] ?? -1);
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
