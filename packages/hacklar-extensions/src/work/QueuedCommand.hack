namespace Lara;

final class QueuedCommand {
    public function __construct(
        public \Lara\QueueEntry $entry,
        public ?string $connection = null,
        public ?string $queue = null,
    ) {}
}
