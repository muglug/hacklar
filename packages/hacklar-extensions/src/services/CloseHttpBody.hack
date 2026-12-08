namespace Hacklar;

use namespace HH\Lib\IO;

final class CloseHttpBody implements \IDisposable {
    public function __construct(private IO\CloseableReadHandle $body) {}
    public function __dispose(): void {
        $this->body->close();
    }
}
