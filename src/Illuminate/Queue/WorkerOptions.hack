namespace Illuminate\Queue;

final class WorkerOptions {
    public function __construct(
        public num $sleep = 3,
        public bool $stopWhenEmpty = false,
        public int $maxJobs = 0,
        public int $maxTime = 0,
        public int $concurrency = 1,
        public bool $once = false,
        public int $stopWhenEmptyFor = 0,
    ) {}
}
