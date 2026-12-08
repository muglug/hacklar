namespace Illuminate\Events;

/**
 * Laravel's Illuminate\Events\QueuedClosure: a closure listener that runs
 * on the queue. Laravel serializes the closure into a CallQueuedListener
 * job. Hack closures cannot be serialized, so the closure is registered on
 * the JobQueue under a job name ("event.closure.<name>") and the event
 * travels as the string its encoder makes, as Dispatcher::listenQueued
 * does. resolve() takes the JobQueue that runs the job and registers it
 * there; the listener it returns pushes onto the configured connection
 * and queue after the configured delay. Laravel's message group and
 * deduplicator (SQS FIFO options) are kept on the object but the queue
 * here has no FIFO groups, so they do not change delivery.
 */
final class QueuedClosure<T> {
    // The name of the connection the job should be sent to.
    public ?string $connection = null;

    // The name of the queue the job should be sent to.
    public ?string $queue = null;

    // The job "group" the job should be sent to.
    public ?string $messageGroup = null;

    // The job deduplicator callback the job should use to generate the
    // deduplication ID.
    public ?(function(T): string) $deduplicator = null;

    // The number of seconds before the job should be made available.
    public int $delay = 0;

    // All of the "catch" callbacks for the queued closure.
    public vec<(function(T, \Throwable): Awaitable<void>)> $catchCallbacks =
        vec[];

    // Create a new queued closure event listener resolver.
    public function __construct(
        public string $name,
        public (function(T): Awaitable<void>) $closure,
        private (function(T): string) $encode,
        private (function(string): T) $decode,
    ) {}

    // Set the desired connection for the job.
    public function onConnection(?string $connection): this {
        $this->connection = $connection;
        return $this;
    }

    // Set the desired queue for the job.
    public function onQueue(?string $queue): this {
        $this->queue = $queue;
        return $this;
    }

    // Set the desired job "group".
    public function onGroup(?string $group): this {
        $this->messageGroup = $group;
        return $this;
    }

    // Set the desired job deduplicator callback.
    public function withDeduplicator(
        ?(function(T): string) $deduplicator,
    ): this {
        $this->deduplicator = $deduplicator;
        return $this;
    }

    // Set the desired delay in seconds for the job.
    public function delay(int $delay): this {
        invariant($delay >= 0, 'Invalid listener delay');
        $this->delay = $delay;
        return $this;
    }

    // Specify a callback that should be invoked if the queued listener job
    // fails.
    public function catch(
        (function(T, \Throwable): Awaitable<void>) $closure,
    ): this {
        $this->catchCallbacks[] = $closure;
        return $this;
    }

    // The job name the closure runs under.
    private function jobName(): string {
        return 'event.closure.'.$this->name;
    }

    // Register the job on $jobs and return the listener that queues it.
    public function resolve(\Hacklar\JobQueue $jobs): EventCallback<T> {
        $job = $this->jobName();
        $closure = $this->closure;
        $decode = $this->decode;
        $catch = $this->catchCallbacks;
        $invoker = new InvokeQueuedClosure();
        $jobs->manage(
            $job,
            async ($_attempt, $payload) ==>
                await $invoker->handle($closure, $decode($payload)),
            $_ ==> shape(),
            async ($_attempt, $payload, $error) ==> await $invoker->failed(
                $closure,
                $decode($payload),
                $catch,
                $error,
            ),
        );
        return async (T $event) ==> {
            $target = $jobs->resolver()($this->connection, $this->queue);
            await $target->push($job, ($this->encode)($event), $this->delay);
        };
    }
}
