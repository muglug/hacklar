namespace Lara;

// A newline-framed binary-safe protocol between two local HHVM processes.
abstract final class WorkerFrame {
  public static function row(mixed $value): RawRow {
    $row = dict[];
    foreach (($value as dict<_, _>) as $key => $field)
      $row[$key as string] = $field;
    return $row;
  }

  public static function encode(mixed $value): string {
    return \base64_encode(\serialize($value))."\n";
  }

  public static function decode(string $frame): mixed {
    $bytes = \base64_decode($frame, true);
    return \unserialize($bytes as string, dict['allowed_classes' => false]);
  }
}

type WorkerRequest = shape('sql' => string, 'params' => vec<mixed>);

final class SqliteDriver implements Driver {
  private bool $closed = false;
  private function __construct(
    private resource $process,
    private resource $input,
    private resource $output,
  ) {}

  public static async function connect(string $path, string $hhvm = 'hhvm'): Awaitable<Database> {
    $pipes = null;
    $command = 'exec '.
      \escapeshellarg($hhvm).
      ' -vEval.Jit=false '.
      \escapeshellarg(__DIR__.'/../../bin/sqlite-worker.hack').
      ' '.
      \escapeshellarg($path);
    $process =
      \proc_open($command, dict[0 => vec['pipe', 'r'], 1 => vec['pipe', 'w']], inout $pipes);
    invariant($process is resource && $pipes is nonnull, 'Cannot start the SQLite worker');
    $input = ($pipes[0] ?? null) as resource;
    $output = ($pipes[1] ?? null) as resource;
    $driver = new SqliteDriver($process, $input, $output);
    try {
      invariant(
        \stream_set_blocking($input, false) && \stream_set_blocking($output, false),
        'SQLite worker pipes must support nonblocking I/O',
      );
      await $driver->reply();
      return new Database($driver);
    } catch (\Throwable $error) {
      await $driver->close();
      throw $error;
    }
  }

  public function dialect(): Dialect {
    return Dialect::SQLITE;
  }

  private async function reply(): Awaitable<QueryResult> {
    $frame = '';
    while (true) {
      $chunk = \fread($this->output, 65536);
      invariant($chunk is string, 'SQLite worker read failed');
      $frame .= $chunk;
      if ($chunk !== '' && \substr($chunk, -1) === "\n") break;
      invariant(!\feof($this->output), 'SQLite worker exited before sending a reply');
      if ($chunk === '') await \stream_await($this->output, \STREAM_AWAIT_READ);
    }
    $reply = WorkerFrame::decode($frame) as dict<_, _>;
    $error = $reply['error'] ?? null;
    if ($error is string) throw new \RuntimeException($error);
    $result = ($reply['result'] ?? null) as dict<_, _>;
    $rows = vec[];
    foreach ((($result['rows'] ?? null) as vec<_>) as $row)
      $rows[] = WorkerFrame::row($row);
    return shape('rows' => $rows, 'affected' => ($result['affected'] ?? null) as int);
  }

  public async function execute(Sql $sql): Awaitable<QueryResult> {
    invariant(!$this->closed, 'SQLite worker is closed');
    $frame = WorkerFrame::encode(shape('sql' => $sql->text(), 'params' => $sql->bindings()));
    $length = \strlen($frame);
    for ($offset = 0; $offset < $length; ) {
      $n = \fwrite($this->input, \substr($frame, $offset, 65536) as string);
      invariant($n is int && $n >= 0, 'SQLite worker write failed');
      $offset += $n;
      if ($offset < $length) await \stream_await($this->input, \STREAM_AWAIT_WRITE);
    }
    return await $this->reply();
  }

  public async function close(): Awaitable<void> {
    if ($this->closed) return;
    $this->closed = true;
    \fclose($this->input);
    while (!\feof($this->output)) {
      await \stream_await($this->output, \STREAM_AWAIT_READ);
      \fread($this->output, 65536);
    }
    \fclose($this->output);
    \proc_close($this->process);
  }
}
