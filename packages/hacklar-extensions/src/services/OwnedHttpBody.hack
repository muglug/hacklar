namespace Hacklar;

use namespace HH\Lib\{IO, OS, Vec};

final class OwnedHttpBody implements IO\CloseableReadHandle {
    use IO\ReadHandleConvenienceMethodsTrait;

    private bool $closed = false;

    public function __construct(
        private IO\CloseableReadHandle $body,
        private vec<OwnedHttpBody> $sources = vec[],
    ) {}

    public function readImpl(?int $maximum = null): string {
        $this->assertOpen();
        return $this->body->readImpl($maximum);
    }

    public function readAllowPartialSuccessAsync(
        ?int $maximum = null,
        ?int $timeout = null,
    ): Awaitable<string> {
        $this->assertOpen();
        return $this->body->readAllowPartialSuccessAsync($maximum, $timeout);
    }

    <<__ReturnDisposable>>
    public function closeWhenDisposed(): \IDisposable {
        return new CloseHttpBody($this);
    }

    public function close(): void {
        if ($this->closed) return;
        $this->closed = true;
        $failure = null;
        foreach (Vec\concat(vec[$this->body], $this->sources) as $handle) {
            try {
                $handle->close();
            } catch (\Throwable $error) {
                $failure ??= $error;
            }
        }
        if ($failure is nonnull) throw $failure;
    }

    private function assertOpen(): void {
        if ($this->closed)
            throw new OS\ErrnoException(OS\Errno::EBADF, 'HTTP body is closed');
    }
}
