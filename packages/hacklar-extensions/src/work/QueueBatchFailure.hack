namespace Hacklar;

final class QueueBatchFailure extends \RuntimeException {
    public function __construct(
        public vec<string> $accepted,
        public vec<string> $failed,
    ) {
        parent::__construct('Some queue messages were rejected');
    }
}
