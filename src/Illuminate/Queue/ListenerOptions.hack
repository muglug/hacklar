namespace Illuminate\Queue;

/**
 * Laravel's queue:listen options: the worker options each queue:work
 * child gets, with the worker name and the environment. The environment
 * reaches the child as APP_ENV (see Listener). Backoff is the worker
 * options' list of delays, joined with commas on the command line.
 */
final class ListenerOptions extends WorkerOptions {
    // Create a new listener options instance.
    public function __construct(
        public string $name = 'default',
        public ?string $environment = null,
        vec<int> $backoff = vec[0],
        WorkerMemoryLimit $memory = 128,
        int $timeout = 60,
        num $sleep = 3,
        int $maxTries = 1,
        bool $force = false,
        num $rest = 0,
    ) {
        parent::__construct(
            $sleep,
            false,
            0,
            0,
            1,
            false,
            0,
            $memory,
            $rest,
            $force,
            $timeout,
            $maxTries,
            $backoff,
        );
    }
}
