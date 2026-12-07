namespace Illuminate\Queue\Events;

final class JobPopping {
    public function __construct(
        public string $connectionName,
        public ?string $queue = null,
    ) {}
}
