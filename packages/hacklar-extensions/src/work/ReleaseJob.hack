namespace Hacklar;

final class ReleaseJob extends \Exception {
    public function __construct(public int $delay) {
        invariant($delay >= 0, 'Invalid release delay');
        parent::__construct('Release job');
    }
}
