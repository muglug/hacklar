namespace Hacklar;

use namespace HH\Lib\{File, IO, Math, OS, Str};
final class CloseHttpBody implements \IDisposable {
    public function __construct(private IO\CloseableReadHandle $body) {}
    public function __dispose(): void {
        $this->body->close();
    }
}

// Pump curl only when callers need data. Its synchronous write callbacks
// deposit incoming batches in an unlinked, request-owned temporary file.
final class CurlResponseBody implements IO\CloseableReadHandle {
    use IO\ReadHandleConvenienceMethodsTrait;

    private bool $closed = false;
    private bool $reading = false;
    private bool $finished = false;
    private ?\Illuminate\Http\Client\ConnectionException $failure = null;
    private int $status = 0;
    private bool $headersReady = false;
    private dict<string, vec<string>> $headers = dict[];

    private function __construct(
        private resource $easy,
        private resource $multi,
        private File\CloseableReadHandle $reader,
        private File\CloseableWriteHandle $writer,
        private int $idleSeconds,
    ) {}

    public static async function open(
        resource $easy,
        int $timeout,
        ?\Hacklar\HttpDeadline $deadline,
    ): Awaitable<\Hacklar\StreamResponse> {
        $multi = null;
        $reader = null;
        $writer = null;
        $exchange = null;
        try {
            using ($temp = File\temporary_file('lara-http-stream-')) {
                $path = $temp->getHandle()->getPath();
                $reader = File\open_read_only($path);
                $writer = File\open_write_only($path);
            }
            $multi = \curl_multi_init();
            $exchange = new \Hacklar\CurlResponseBody(
                $easy,
                $multi,
                $reader,
                $writer,
                $timeout,
            );
            $exchange->initialize();
            await $exchange->until(
                () ==> $exchange->headersReady,
                null,
                $deadline,
            );
            if (!$exchange->headersReady)
                throw $exchange->failure ??
                    new \Illuminate\Http\Client\ConnectionException(
                        'Incomplete HTTP response headers',
                    );
            $deadline?->remainingMilliseconds();
            return shape(
                'status' => $exchange->status,
                'headers' => $exchange->headers,
                'body' => $exchange,
            );
        } catch (\Throwable $error) {
            if ($exchange is nonnull) $exchange->close();
            else {
                $reader?->close();
                $writer?->close();
                if ($multi is nonnull) \curl_multi_close($multi);
                \curl_close($easy);
            }
            throw $error;
        }
    }

    private function initialize(): void {
        invariant(
            \curl_setopt_array(
                $this->easy,
                dict[
                    \CURLOPT_TIMEOUT => 0,
                    \CURLOPT_LOW_SPEED_LIMIT => 1,
                    \CURLOPT_LOW_SPEED_TIME => $this->idleSeconds,
                    \CURLOPT_SUPPRESS_CONNECT_HEADERS => true,
                    \CURLOPT_HEADERFUNCTION => (resource $_, string $line) ==>
                        $this->header($line),
                    \CURLOPT_WRITEFUNCTION => (resource $_, string $bytes) ==>
                        $this->append($bytes),
                ],
            ),
            'Cannot configure HTTP stream',
        );
        invariant(
            \curl_multi_add_handle($this->multi, $this->easy) === \CURLM_OK,
            'Cannot start HTTP stream',
        );
    }

    private function header(string $line): int {
        if (!$this->headersReady) {
            if (Str\starts_with($line, 'HTTP/')) {
                $parts = Str\split($line, ' ', 3);
                $this->status = (int)($parts[1] ?? '0');
                $this->headers = dict[];
            } else if (Str\trim($line) === '') {
                if ($this->status >= 200 || $this->status === 101)
                    $this->headersReady = true;
            } else {
                $parts = Str\split($line, ':', 2);
                $value = $parts[1] ?? null;
                if ($value is nonnull) {
                    $name = Str\lowercase($parts[0]);
                    $this->headers[$name] ??= vec[];
                    $this->headers[$name][] = Str\trim($value);
                }
            }
        }
        return Str\length($line);
    }

    private function append(string $data): int {
        $length = Str\length($data);
        $fd = $this->writer->getFileDescriptor();
        while ($data !== '') {
            $written = OS\write($fd, $data);
            invariant($written > 0, 'Cannot spool HTTP stream');
            $data = Str\slice($data, $written);
        }
        return $length;
    }

    private function advance(): void {
        $active = 0;
        do {
            $result = \curl_multi_exec($this->multi, inout $active);
        } while ($result === \CURLM_CALL_MULTI_PERFORM);
        if ($result !== \CURLM_OK) {
            $this->finished = true;
            throw new \Illuminate\Http\Client\ConnectionException(
                'Cannot advance HTTP stream',
            );
        }
        if ($active !== 0) return;
        $this->finished = true;
        try {
            $left = 0;
            $info = \curl_multi_info_read($this->multi, inout $left);
            invariant($left === 0, 'Unexpected extra HTTP completion');
            \Hacklar\CurlClient::checkTransfer($this->easy, $info);
        } catch (\Illuminate\Http\Client\ConnectionException $error) {
            $this->failure = $error;
        }
    }

    private async function until(
        (function(): bool) $ready,
        ?int $timeoutNs,
        ?\Hacklar\HttpDeadline $deadline,
    ): Awaitable<void> {
        $start = \clock_gettime_ns(\CLOCK_MONOTONIC);
        $timeout = $timeoutNs ?? $this->idleSeconds * 1000000000;
        while (!$this->closed && !$this->finished && !$ready()) {
            $deadline?->remainingMilliseconds();
            $this->advance();
            if ($ready() || $this->finished) break;
            $remaining =
                $timeout - (\clock_gettime_ns(\CLOCK_MONOTONIC) - $start);
            if ($timeout > 0 && $remaining <= 0)
                throw new \Illuminate\Http\Client\ConnectionException(
                    'HTTP stream timed out',
                    \CURLE_OPERATION_TIMEDOUT,
                );
            $wait = 1000000000;
            if ($timeout > 0)
                $wait = Math\minva($wait, $remaining);
            if ($deadline is nonnull)
                $wait = Math\minva(
                    $wait,
                    $deadline->remainingMilliseconds() * 1000000,
                );
            await \Hacklar\CurlClient::awaitActivity($this->multi, $wait);
        }
    }

    private function available(): int {
        return $this->writer->tell() - $this->reader->tell();
    }

    public function readImpl(?int $maximum = null): string {
        $this->validateRead($maximum);
        $maximum ??= 65536;
        $count = $this->available();
        if ($count > 0) {
            $bytes = $this->reader->readImpl(Math\minva($maximum, $count));
            if ($this->available() === 0) {
                $this->writer->truncate(0);
                $this->writer->seek(0);
                $this->reader->seek(0);
            }
            return $bytes;
        }
        if ($this->failure is nonnull) throw $this->failure;
        if ($this->finished) return '';
        throw new OS\BlockingIOException(
            OS\Errno::EAGAIN,
            'Waiting for an HTTP body',
        );
    }

    public async function readAllowPartialSuccessAsync(
        ?int $maximum = null,
        ?int $timeoutNs = null,
    ): Awaitable<string> {
        $this->validateRead($maximum);
        if ($timeoutNs is nonnull && $timeoutNs <= 0)
            throw new OS\ErrnoException(
                OS\Errno::EINVAL,
                'Expected a positive read timeout',
            );
        $this->reading = true;
        try {
            await $this->until(() ==> $this->available() > 0, $timeoutNs, null);
        } finally {
            $this->finishReading();
        }
        return $this->readImpl($maximum);
    }

    private function validateRead(?int $maximum): void {
        if ($this->closed)
            throw new OS\ErrnoException(OS\Errno::EBADF, 'HTTP body is closed');
        if ($this->reading)
            throw new OS\ErrnoException(
                OS\Errno::EBUSY,
                'HTTP body already has a pending read',
            );
        if ($maximum is nonnull && $maximum <= 0)
            throw new OS\ErrnoException(
                OS\Errno::EINVAL,
                'Expected a positive read size',
            );
    }

    <<__ReturnDisposable>>
    public function closeWhenDisposed(): \IDisposable {
        return new \Hacklar\CloseHttpBody($this);
    }

    public function close(): void {
        if ($this->closed) return;
        $this->closed = true;
        if (!$this->reading) $this->release();
    }

    private function finishReading(): void {
        $this->reading = false;
        if ($this->closed) $this->release();
    }

    private function release(): void {
        \curl_multi_remove_handle($this->multi, $this->easy);
        \curl_multi_close($this->multi);
        \curl_close($this->easy);
        $this->reader->close();
        $this->writer->close();
    }
}
