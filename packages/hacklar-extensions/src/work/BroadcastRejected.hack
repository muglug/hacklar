namespace Hacklar;

final class BroadcastRejected extends \RuntimeException {
    public function __construct(public int $status) {
        parent::__construct('Broadcast service returned HTTP '.(string)$status);
    }
}
