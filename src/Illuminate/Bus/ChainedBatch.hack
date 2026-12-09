namespace Illuminate\Bus;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Container\Container;

// A job that may be chained: a job, a batch or a chained batch.
case type Chainable = \Hacklar\QueuedCommand | ChainedBatch | PendingBatch;

// What PendingChain::prepend() and append() take: one job, or a list of
// jobs (Laravel wraps the argument in a collection).
case type ChainJobs = \Hacklar\QueuedCommand
    | ChainedBatch
    | PendingBatch
    | vec<Chainable>;

/**
 * Laravel's ChainedBatch: a batch inside a chain, queued as a job that
 * dispatches the batch and moves the rest of the chain into the batch's
 * "finally" callbacks. It is queued as the job named JOB, whose payload
 * holds the batch's name, options and jobs as JSON (each job a serialized
 * QueuedCommand, a chain a list of them), where Laravel serializes the
 * object; the worker runs it through fromQueuedCommand() and handle().
 *
 * Laravel builds the batch's callbacks as closures that capture the chain
 * catch callbacks and the next job. Here the batch options keep those
 * (under chainCatchCallbacks and chainedNext) and the callbacks are the
 * built-in CATCH_CALLBACK and FINALLY_CALLBACK of
 * HackCompat\Bus\BatchCallbacks. The batch is created directly as a
 * PendingBatch on the container where Laravel asks the bus to create it.
 * It uses Batchable, Dispatchable, InteractsWithQueue and Queueable, as
 * Laravel's does; dispatch() sends toQueuedCommand() through the bus.
 */
final class ChainedBatch implements \Illuminate\Contracts\Queue\ShouldQueue {
    use Batchable;
    use \Illuminate\Foundation\Bus\Dispatchable;
    use \Illuminate\Queue\InteractsWithQueue;
    use Queueable;

    // The job name the chained batch is queued under.
    const string JOB = 'bus.chained-batch';

    // The built-in batch callback that runs the chain's catch callbacks.
    const string CATCH_CALLBACK = 'Illuminate\\Bus\\ChainedBatch@catch';

    // The built-in batch callback that dispatches the rest of the chain.
    const string FINALLY_CALLBACK = 'Illuminate\\Bus\\ChainedBatch@finally';

    // The batch option holding the serialized next job of the chain.
    const string NEXT_OPTION = 'chainedNext';

    // The batch option holding the chain's catch callbacks.
    const string CATCH_OPTION = 'chainCatchCallbacks';

    // The collection of batched jobs.
    public vec<BatchJob> $jobs;

    // The name of the batch.
    public string $name;

    // The batch options.
    public dict<string, mixed> $options;

    // Create a new chained batch instance.
    public function __construct(PendingBatch $batch) {
        $this->jobs = self::prepareNestedBatches($batch->jobs);

        $this->name = $batch->name;
        $this->options = $batch->options;

        $this->queue = $batch->queue();
        $this->connection = $batch->connection();
    }

    // Prepare any nested batches within the given collection of jobs.
    public static function prepareNestedBatches(
        vec<BatchJob> $jobs,
    ): vec<BatchJob> {
        return Vec\map($jobs, (BatchJob $job): BatchJob ==> {
            if ($job is vec<_>) return self::prepareNestedChain($job);
            if ($job is PendingBatch) return new ChainedBatch($job);
            return $job;
        });
    }

    // Hack-only: prepareNestedBatches() for the jobs of a chain.
    public static function prepareNestedChain(
        vec<Chainable> $jobs,
    ): vec<\Hacklar\QueuedCommand> {
        return Vec\map($jobs, $job ==> self::prepareNestedJob($job));
    }

    /**
     * Hack-only: prepareNestedBatches() for one chained job. A pending batch
     * becomes a ChainedBatch, and the result is the bus command that queues
     * it, since Hack's case types expose no members of their variants.
     */
    public static function prepareNestedJob(
        Chainable $job,
    ): \Hacklar\QueuedCommand {
        return self::queuedCommand($job);
    }

    // Handle the job.
    public async function handle(): Awaitable<void> {
        await $this->attachRemainderOfChainToEndOfBatch($this->toPendingBatch())
            ->dispatch();
    }

    // Convert the chained batch instance into a pending batch.
    public function toPendingBatch(): PendingBatch {
        $batch = new PendingBatch(Container::getInstance(), $this->jobs);

        $batch->name = $this->name;
        $batch->options = $this->options;

        $queue = $this->queue;
        if ($queue is nonnull && $queue !== '') $batch->onQueue($queue);

        $connection = $this->connection;
        if ($connection is nonnull && $connection !== '')
            $batch->onConnection($connection);

        $catch = $this->chainCatchCallbacks ?? vec[];
        if (!C\is_empty($catch)) {
            $batch->withOption(self::CATCH_OPTION, $catch);
            $batch->catch(self::CATCH_CALLBACK);
        }

        return $batch;
    }

    // Move the remainder of the chain to a "finally" batch callback.
    protected function attachRemainderOfChainToEndOfBatch(
        PendingBatch $batch,
    ): PendingBatch {
        if (!C\is_empty($this->chained)) {
            $next =
                \Hacklar\QueuedCommand::unserialize(C\firstx($this->chained));

            $next->chained = Vec\drop($this->chained, 1);

            $next->onConnection($next->connection ?? $this->chainConnection);
            $next->onQueue($next->queue ?? $this->chainQueue);

            $next->chainConnection = $this->chainConnection;
            $next->chainQueue = $this->chainQueue;
            $next->chainCatchCallbacks = $this->chainCatchCallbacks;

            $batch->withOption(self::NEXT_OPTION, $next->serialize());
            $batch->finally(self::FINALLY_CALLBACK);

            $this->chained = vec[];
        }

        return $batch;
    }

    // Hack-only: the built-in catch callback; runs the chain's catch callbacks.
    public static async function invokeChainCatchCallbacksForBatch(
        Batch $batch,
        ?\Throwable $exception,
    ): Awaitable<void> {
        if ($batch->allowsFailures() || $exception is null) return;
        foreach (
            Batch::callbackNames($batch->options, self::CATCH_OPTION) as $name
        ) {
            $callback = \HackCompat\Bus\BatchCallbacks::chainCatch($name);
            await $callback($exception);
        }
    }

    // Hack-only: the built-in finally callback; dispatches the rest of the chain.
    public static async function dispatchRemainderOfChain(
        Batch $batch,
        ?\Throwable $_exception,
    ): Awaitable<void> {
        $next = Batch::stringOption($batch->options, self::NEXT_OPTION);
        if ($batch->cancelled() || $next is null) return;
        await Container::getInstance()
            ->get<\Illuminate\Contracts\Bus\Dispatcher>()
            ->dispatch<mixed>(\Hacklar\QueuedCommand::unserialize($next));
    }

    // Hack-only: the bus command that queues this chained batch.
    public function toQueuedCommand(): \Hacklar\QueuedCommand {
        $command = new \Hacklar\QueuedCommand(shape(
            'name' => self::JOB,
            'payload' => \Hacklar\QueuedCommand::encodeJson(dict[
                'name' => $this->name,
                'options' => $this->options,
                'jobs' => Vec\map(
                    $this->jobs,
                    (BatchJob $job): mixed ==> $job is vec<_>
                        ? Vec\map(
                            $job,
                            $link ==> self::queuedCommand($link)->serialize(),
                        )
                        : self::queuedCommand($job)->serialize(),
                ),
            ]),
        ));
        $command->connection = $this->connection;
        $command->queue = $this->queue;
        $command->delay = $this->delay;
        $command->chained = $this->chained;
        $command->chainConnection = $this->chainConnection;
        $command->chainQueue = $this->chainQueue;
        $command->chainCatchCallbacks = $this->chainCatchCallbacks;
        $command->batchId = $this->batchId;
        return $this->withJobOptions($command);
    }

    // Hack-only: the chained batch a queued command carries.
    public static function fromQueuedCommand(
        \Hacklar\QueuedCommand $command,
    ): ChainedBatch {
        $payload = \Hacklar\QueuedCommand::stringKeyed(
            \Hacklar\QueuedCommand::decodeJson($command->entry['payload']),
        );
        $jobs = vec[];
        $encoded = $payload['jobs'] ?? null;
        if (!($encoded is vec<_>))
            throw new \Illuminate\Queue\InvalidPayloadException(
                'Malformed chained batch',
            );
        foreach ($encoded as $job) {
            if ($job is string) {
                $jobs[] = \Hacklar\QueuedCommand::unserialize($job);
            } else if ($job is vec<_>) {
                $jobs[] = Vec\map(
                    $job,
                    $link ==>
                        \Hacklar\QueuedCommand::unserialize($link as string),
                );
            } else {
                throw new \Illuminate\Queue\InvalidPayloadException(
                    'Malformed chained batch',
                );
            }
        }
        $pending = new PendingBatch(Container::getInstance(), $jobs);
        $pending->name = (string)($payload['name'] ?? '');
        $pending->options =
            \Hacklar\QueuedCommand::stringKeyed($payload['options'] ?? null);

        $batch = new ChainedBatch($pending);
        $batch->connection = $command->connection;
        $batch->queue = $command->queue;
        $batch->delay = $command->delay;
        $batch->chained = $command->chained;
        $batch->chainConnection = $command->chainConnection;
        $batch->chainQueue = $command->chainQueue;
        $batch->chainCatchCallbacks = $command->chainCatchCallbacks;
        $batch->batchId = $command->batchId;
        return $batch;
    }

    // Hack-only: the bus command that queues a job.
    public static function queuedCommand(
        Chainable $job,
    ): \Hacklar\QueuedCommand {
        if ($job is \Hacklar\QueuedCommand) return $job;
        if ($job is PendingBatch)
            return (new ChainedBatch($job))->toQueuedCommand();
        return $job->toQueuedCommand();
    }
}
