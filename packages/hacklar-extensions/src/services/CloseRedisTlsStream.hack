namespace Hacklar;

final class CloseRedisTlsStream implements \IDisposable {
    public function __construct(private \Hacklar\RedisTlsStream $stream) {}
    public function __dispose(): void {
        $this->stream->close();
    }
}
