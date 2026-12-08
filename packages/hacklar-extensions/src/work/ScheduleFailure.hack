namespace Hacklar;

final class ScheduleFailure {
    public function __construct(
        public string $name,
        public string $stage,
        public \Throwable $error,
    ) {}
}
