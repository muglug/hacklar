namespace Illuminate\Queue;

// A queued closure job's body; it receives the job.
type QueuedClosureJob = (function(CallQueuedClosure): Awaitable<void>);

/**
 * Laravel's job that runs a closure on the queue. Laravel serializes the
 * closure, with the values it captured, into the job. Hack closures
 * cannot be serialized, so the closure is registered on the JobQueue under
 * a job name ("queue.closure.<name>") when the application boots, and the
 * queued job carries no payload: the closure reads anything it needs at
 * run time. Failure callbacks are registered with the closure the same
 * way. displayName() names the closure where Laravel reads its file and
 * line by reflection. Laravel's Batchable, Dispatchable and
 * SerializesModels are not used: dispatch() pushes the job.
 */
final class CallQueuedClosure
    implements \Illuminate\Contracts\Queue\ShouldQueue {
    use InteractsWithQueue;

    // The name assigned to the job.
    public ?string $name = null;

    // The callbacks that should be executed on failure.
    public vec<(function(\Throwable): Awaitable<void>)> $failureCallbacks =
        vec[];

    // Indicate if the job should be deleted when models are missing.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    public bool $deleteWhenMissingModels = true;

    // Create a new job instance for the closure registered as $closureName.
    public function __construct(
        public string $closureName,
        public QueuedClosureJob $closure,
    ) {}

    // Create a new job instance.
    public static function create(
        string $closureName,
        QueuedClosureJob $job,
    ): CallQueuedClosure {
        return new self($closureName, $job);
    }

    // Execute the job.
    public async function handle(): Awaitable<void> {
        await ($this->closure)($this);
    }

    // Add a callback to be executed if the job fails.
    public function onFailure(
        (function(\Throwable): Awaitable<void>) $callback,
    ): this {
        $this->failureCallbacks[] = $callback;
        return $this;
    }

    // Handle a job failure.
    public async function failed(\Throwable $e): Awaitable<void> {
        foreach ($this->failureCallbacks as $callback)
            await $callback($e);
    }

    // Get the display name for the queued job.
    public function displayName(): string {
        $name = $this->name;
        $prefix = $name is null ? '' : $name.' - ';
        return $prefix.'Closure ('.$this->closureName.')';
    }

    // Assign a name to the job.
    public function name(string $name): this {
        $this->name = $name;
        return $this;
    }

    // Hack-only: the job name the closure runs under.
    public function jobName(): string {
        return 'queue.closure.'.$this->closureName;
    }

    /**
     * Hack-only: register the closure on $jobs, as the application does
     * for each queued closure at boot. Each run gets a fresh job object
     * with the queue job set, so a closure can release or delete it.
     */
    public function register(\Hacklar\JobQueue $jobs): void {
        $closure = $this->closure;
        $callbacks = $this->failureCallbacks;
        $closureName = $this->closureName;
        $name = $this->name;
        $instance = (\Illuminate\Queue\Jobs\Job $attempt) ==> {
            $job = (new self($closureName, $closure))->setJob($attempt);
            $job->name = $name;
            $job->failureCallbacks = $callbacks;
            return $job;
        };
        $jobs->manage(
            $this->jobName(),
            async ($attempt, $_payload) ==> await $instance($attempt)->handle(),
            $_ ==> shape(),
            async ($attempt, $_payload, $error) ==>
                await $instance($attempt)->failed($error),
        );
    }

    // Hack-only: push the job onto $connection and $queue (the resolver's
    // defaults when null) after $delay seconds; returns the job ID.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API: dispatch returns the job. */
    public async function dispatch(
        \Hacklar\JobQueue $jobs,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $connection = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $queue = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $delay = 0,
    ): Awaitable<string> {
        return await $jobs->resolver()($connection, $queue)
            ->push($this->jobName(), '', $delay);
    }
}
