namespace Hacklar;

use namespace HH\Lib\{IO, OS, Regex, Str, Vec};
final class CloseRedisTlsStream implements \IDisposable {
    public function __construct(private \Hacklar\RedisTlsStream $stream) {}
    public function __dispose(): void {
        $this->stream->close();
    }
}

// HHVM's native TLS streams do not verify DNS SANs or expose SNI. Use an
// OpenSSL TLS connection with nonblocking streams behind an HSL IO handle.
final class RedisTlsStream implements IO\CloseableReadWriteHandle {
    use IO\ReadHandleConvenienceMethodsTrait;
    use IO\WriteHandleConvenienceMethodsTrait;

    private bool $closed = false;
    private int $pending = 0;

    private function __construct(
        private resource $process,
        private resource $output,
        private resource $input,
        private resource $diagnostics,
    ) {}

    public static async function connect(
        string $host,
        int $port,
        ?string $caFile,
        int $timeout,
    ): Awaitable<\Hacklar\RedisTlsStream> {
        $started = \clock_gettime_ns(\CLOCK_MONOTONIC);
        $peer = Str\strip_suffix($host, '.');
        $ip = \filter_var($peer, \FILTER_VALIDATE_IP) is string;
        invariant(
            $ip ||
                Regex\matches($peer, re'/^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$/D'),
            'Invalid Redis TLS peer name',
        );
        $address = Str\contains($host, ':') ? '['.$host.']' : $host;
        $args = vec[
            'openssl',
            's_client',
            '-quiet',
            '-brief',
            '-nocommands',
            '-no_ign_eof',
            '-verify_return_error',
            '-verify_quiet',
            '-min_protocol',
            'TLSv1.2',
            '-connect',
            $address.':'.(string)$port,
            $ip ? '-verify_ip' : '-verify_hostname',
            $peer,
        ];
        if (!$ip) {
            $args[] = '-servername';
            $args[] = $peer;
        }
        if ($caFile is nonnull) {
            $args[] = '-verifyCAfile';
            $args[] = $caFile;
        }
        $env = dict['LC_ALL' => 'C'];
        foreach (vec['PATH', 'SSL_CERT_FILE', 'SSL_CERT_DIR'] as $name) {
            $value = \getenv($name);
            if ($value is string) $env[$name] = $value;
        }

        // In this HHVM, posix_spawnp can keep its exec-status pipe open across
        // exec on Linux. proc_open supports a long-lived TLS subprocess.
        $pipes = null;
        $process = \proc_open(
            'exec '.
            Str\join(
                Vec\map($args, $argument ==> \escapeshellarg($argument)),
                ' ',
            ),
            dict[
                0 => vec['pipe', 'r'],
                1 => vec['pipe', 'w'],
                2 => vec['pipe', 'w'],
            ],
            inout $pipes,
            null,
            $env,
        );
        if (!($process is resource) || $pipes is null)
            throw new OS\ErrnoException(
                OS\Errno::EIO,
                'Cannot start OpenSSL for Redis TLS',
            );
        $input = ($pipes[0] ?? null) as resource;
        $output = ($pipes[1] ?? null) as resource;
        $diagnostics = ($pipes[2] ?? null) as resource;
        $stream = new self($process, $output, $input, $diagnostics);
        try {
            foreach (vec[$input, $output, $diagnostics] as $pipe)
                invariant(
                    \stream_set_blocking($pipe, false),
                    'Cannot configure Redis TLS pipe',
                );
            await $stream->verify($started, $timeout);
            return $stream;
        } catch (\Throwable $error) {
            $stream->close();
            throw $error;
        }
    }

    public function readImpl(?int $max_bytes = null): string {
        $this->assertOpen();
        return self::readPipe($this->output, $max_bytes ?? 8192);
    }

    public function readAllowPartialSuccessAsync(
        ?int $max_bytes = null,
        ?int $timeout_ns = null,
    ): Awaitable<string> {
        return $this->transfer(
            $this->output,
            \STREAM_AWAIT_READ,
            $timeout_ns,
            () ==> $this->readImpl($max_bytes),
        );
    }

    protected function writeImpl(string $bytes): int {
        $this->assertOpen();
        if ($bytes === '') return 0;
        $written = \fwrite($this->input, $bytes);
        if (!($written is int))
            throw new OS\ErrnoException(
                OS\Errno::EPIPE,
                'Redis TLS input is closed',
            );
        if ($written === 0)
            throw new OS\BlockingIOException(
                OS\Errno::EAGAIN,
                'Redis TLS input is not ready',
            );
        return $written;
    }

    public function writeAllowPartialSuccessAsync(
        string $bytes,
        ?int $timeout_ns = null,
    ): Awaitable<int> {
        return $this->transfer(
            $this->input,
            \STREAM_AWAIT_WRITE,
            $timeout_ns,
            () ==> $this->writeImpl($bytes),
        );
    }

    private static function readPipe(resource $pipe, int $size): string {
        invariant($size > 0, 'Redis TLS read size must be positive');
        $data = \fread($pipe, $size);
        if (!($data is string))
            throw new OS\ErrnoException(
                OS\Errno::EIO,
                'Cannot read Redis TLS output',
            );
        if ($data === '' && !\feof($pipe))
            throw new OS\BlockingIOException(
                OS\Errno::EAGAIN,
                'Redis TLS output is not ready',
            );
        return $data;
    }

    private async function transfer<T>(
        resource $pipe,
        int $event,
        ?int $timeout,
        (function(): T) $operation,
    ): Awaitable<T> {
        $this->assertOpen();
        $this->pending++;
        try {
            $started = \clock_gettime_ns(\CLOCK_MONOTONIC);
            while (true) {
                $this->assertOpen();
                try {
                    return $operation();
                } catch (OS\BlockingIOException $_) {
                }
                $remaining = $timeout is null
                    ? 0.0
                    : self::remaining($started, $timeout) / 1000000000.0;
                $ready = await \stream_await($pipe, $event, $remaining);
                if ($ready === \STREAM_AWAIT_TIMEOUT)
                    throw new OS\ErrnoException(
                        OS\Errno::ETIMEDOUT,
                        'Redis TLS operation timed out',
                    );
                if ($ready !== \STREAM_AWAIT_READY)
                    throw new OS\ErrnoException(
                        OS\Errno::EPIPE,
                        'Redis TLS pipe is closed',
                    );
            }
        } finally {
            $this->pending--;
            if ($this->closed && $this->pending === 0) $this->release();
        }
    }

    private function assertOpen(): void {
        if ($this->closed)
            throw new OS\ErrnoException(
                OS\Errno::EPIPE,
                'Redis TLS connection is closed',
            );
    }

    private static function remaining(int $started, int $timeout): int {
        $remaining =
            $timeout - (\clock_gettime_ns(\CLOCK_MONOTONIC) - $started);
        if ($remaining <= 0)
            throw new OS\ErrnoException(
                OS\Errno::ETIMEDOUT,
                'Redis TLS operation timed out',
            );
        return $remaining;
    }

    private async function verify(int $started, int $timeout): Awaitable<void> {
        $details = "\n";
        try {
            while (Str\length($details) < 8192) {
                $chunk = await $this->transfer(
                    $this->diagnostics,
                    \STREAM_AWAIT_READ,
                    self::remaining($started, $timeout),
                    () ==> self::readPipe($this->diagnostics, 1024),
                );
                if ($chunk === '') break;
                $details .= $chunk;
                if (
                    Str\contains($details, "\nCONNECTION ESTABLISHED\n") &&
                    Str\contains($details, "\nVerification: OK\n")
                ) return;
            }
        } catch (OS\ErrnoException $failure) {
            if ($failure->getErrno() !== OS\Errno::EPIPE) throw $failure;
        }
        throw new OS\ErrnoException(
            OS\Errno::ECONNABORTED,
            'Redis TLS handshake or peer verification failed',
        );
    }

    <<__ReturnDisposable>>
    public function closeWhenDisposed(): \IDisposable {
        return new \Hacklar\CloseRedisTlsStream($this);
    }

    public function close(): void {
        if ($this->closed) return;
        $this->closed = true;
        // End the peer pipes first so pending stream_await calls wake on EOF.
        // Closing a descriptor while its poll registration is pending can leave
        // that waiter asleep indefinitely on this HHVM release.
        \proc_terminate($this->process, \SIGKILL);
        if ($this->pending === 0) $this->release();
    }

    private function release(): void {
        try {
            foreach (
                vec[$this->input, $this->output, $this->diagnostics] as $pipe
            )
                \fclose($pipe);
        } finally {
            \proc_close($this->process);
        }
    }
}
