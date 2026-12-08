namespace Hacklar;

final class ScheduleEvent {
    public function __construct(
        public \Hacklar\ScheduleEventKind $kind,
        public string $name,
        public string $description,
        public ?\Hacklar\ScheduleResult $result = null,
        public ?\Hacklar\ScheduleSkipReason $reason = null,
    ) {}
}
