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
 * line by reflection. It uses Laravel's Batchable, Dispatchable,
 * InteractsWithQueue and Queueable: dispatch() sends the job through the
 * bus as a bus command (toQueuedCommand()), with its connection, queue,
 * delay, chain and batch. It uses SerializesModels as upstream does, but
 * the job carries no payload and HHVM's serialize() does not call
 * __serialize(), so nothing is swapped for model identifiers.
 */
final class CallQueuedClosure
    implements \Illuminate\Contracts\Queue\ShouldQueue {
    use \Illuminate\Bus\Batchable;
    use \Illuminate\Foundation\Bus\Dispatchable;
    use InteractsWithQueue;
    use \Illuminate\Bus\Queueable;
    use SerializesModels;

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

    // Hack-only: the bus command that queues the closure's job.
    public function toQueuedCommand(): \Hacklar\QueuedCommand {
        $entry = shape('name' => $this->jobName(), 'payload' => '');
        $delay = $this->delay;
        if ($delay is nonnull && $delay > 0) $entry['delay'] = $delay;
        $command =
            new \Hacklar\QueuedCommand($entry, $this->connection, $this->queue);
        $command->chained = $this->chained;
        $command->chainConnection = $this->chainConnection;
        $command->chainQueue = $this->chainQueue;
        $command->chainCatchCallbacks = $this->chainCatchCallbacks;
        $command->batchId = $this->batchId;
        $command->afterCommit = $this->afterCommit;
        return $this->withJobOptions($command);
    }

    // Hack-only: push the job straight onto $connection and $queue of the
    // JobQueue (the resolver's defaults when null) after $delay seconds,
    // bypassing the bus; returns the job ID.
    /* HAKANA_IGNORE[UnusedReturnValue] Returns the job ID. */
    public async function dispatchTo(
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
