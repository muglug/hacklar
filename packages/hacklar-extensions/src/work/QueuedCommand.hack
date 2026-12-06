namespace Hacklar;

final class QueuedCommand {
    public function __construct(
        public \Hacklar\QueueEntry $entry,
        public ?string $connection = null,
        public ?string $queue = null,
    ) {}
}
