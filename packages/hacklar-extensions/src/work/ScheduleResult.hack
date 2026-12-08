namespace Hacklar;

final class ScheduleResult {
    public function __construct(
        public string $name,
        public string $description,
        public ?\Throwable $error,
        public ?int $exitCode,
        public int $durationNs,
        public ?\Illuminate\Contracts\Process\ProcessResult $process = null,
    ) {}

    public function succeeded(): bool {
        return $this->error is null;
    }
}
