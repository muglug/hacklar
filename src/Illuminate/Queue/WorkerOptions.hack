namespace Illuminate\Queue;

case type WorkerMemoryLimit = int | string;

/* HAKANA_IGNORE[MissingFinalOrAbstract] ListenerOptions extends it, as in Laravel. */
class WorkerOptions {
    // Create a new worker options instance. A timeout or maxTries of 0
    // means none, and null leaves the job queue's own default (queue:work
    // without --timeout or --tries); concurrency and once are Hack-only
    // trailing options.
    public function __construct(
        public string $name = 'default',
        public vec<int> $backoff = vec[0],
        public WorkerMemoryLimit $memory = 128,
        public ?int $timeout = 60,
        public num $sleep = 3,
        public ?int $maxTries = 1,
        public bool $force = false,
        public bool $stopWhenEmpty = false,
        public int $maxJobs = 0,
        public int $maxTime = 0,
        public num $rest = 0,
        public int $stopWhenEmptyFor = 0,
        public int $concurrency = 1,
        public bool $once = false,
    ) {}
}
