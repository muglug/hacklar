namespace Illuminate\Queue;

case type WorkerMemoryLimit = int | string;

/* HAKANA_IGNORE[MissingFinalOrAbstract] ListenerOptions extends it, as in Laravel. */
class WorkerOptions {
    public function __construct(
        public num $sleep = 3,
        public bool $stopWhenEmpty = false,
        public int $maxJobs = 0,
        public int $maxTime = 0,
        public int $concurrency = 1,
        public bool $once = false,
        public int $stopWhenEmptyFor = 0,
        public WorkerMemoryLimit $memory = 128,
        public num $rest = 0,
        public bool $force = false,
        public ?int $timeout = null,
        public ?int $maxTries = null,
        public vec<int> $backoff = vec[],
    ) {}
}
