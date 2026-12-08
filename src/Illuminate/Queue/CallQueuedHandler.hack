namespace Illuminate\Queue;

use namespace HH\Lib\C;
use type Illuminate\Queue\Jobs\Job;

/**
 * Laravel's CallQueuedHandler: the bookkeeping around a queued bus command
 * (Hacklar\QueuedCommand) once it has run. Laravel's handler also
 * unserializes the command and runs it through the dispatcher and its
 * middleware; here Hacklar\JobQueue runs the registered handler for the
 * job's name, then calls this handler, which dispatches the next job in
 * the chain, records the batch outcome and runs the chain's catch
 * callbacks. The command is the job's QueuedCommand rather than a
 * separate argument, as the job carries it.
 */
final class CallQueuedHandler {
    // Create a new handler instance.
    public function __construct(
        protected \Illuminate\Bus\Dispatcher $dispatcher,
        protected ?\Illuminate\Log\Logger $logger = null,
    ) {}

    // Hack-only: after the job succeeds or deletes itself, dispatch the
    // next job in its chain, then record the batch success.
    public async function completed(Job $job): Awaitable<void> {
        $command = $job->command();
        if ($command is null) return;
        await $this->ensureNextJobInChainIsDispatched($command);
        await $this->ensureSuccessfulBatchJobIsRecorded($job);
    }

    // Ensure the next job in the chain is dispatched if applicable.
    protected async function ensureNextJobInChainIsDispatched(
        \Hacklar\QueuedCommand $command,
    ): Awaitable<void> {
        if (!C\is_empty($command->chained))
            await $command->dispatchNextJobInChain($this->dispatcher);
    }

    // Ensure the batch is notified of the successful job completion.
    protected async function ensureSuccessfulBatchJobIsRecorded(
        Job $job,
    ): Awaitable<void> {
        $batch = await $job->batch();
        if ($batch is nonnull) await $batch->recordSuccessfulJob($job->id);
    }

    // Handle a job whose models are missing: it is deleted and counts as a
    // batch success, as Laravel's handleModelNotFound does with
    // deleteWhenMissingModels.
    public async function handleModelNotFound(Job $job): Awaitable<void> {
        try {
            await $this->ensureSuccessfulBatchJobIsRecorded($job);
        } catch (\Throwable $error) {
            $this->report('Job batch callback failed', $job, $error);
        }
    }

    // Call the failed method on the job instance: record the batch failure
    // and run the chain's catch callbacks.
    public async function failed(Job $job, \Throwable $e): Awaitable<void> {
        $command = $job->command();
        if ($command is null || $e is InvalidPayloadException) return;
        try {
            await $this->ensureFailedBatchJobIsRecorded($job, $e);
            await $this->ensureChainCatchCallbacksAreInvoked($command, $e);
        } catch (\Throwable $error) {
            $this->report(
                'Job batch or chain failure callback failed',
                $job,
                $error,
            );
        }
    }

    // Ensure the batch is notified of the failed job.
    protected async function ensureFailedBatchJobIsRecorded(
        Job $job,
        \Throwable $e,
    ): Awaitable<void> {
        $batch = await $job->batch();
        if ($batch is nonnull) await $batch->recordFailedJob($job->id, $e);
    }

    // Ensure the chained job catch callbacks are invoked.
    protected async function ensureChainCatchCallbacksAreInvoked(
        \Hacklar\QueuedCommand $command,
        \Throwable $e,
    ): Awaitable<void> {
        await $command->invokeChainCatchCallbacks($e);
    }

    private function report(
        string $message,
        Job $job,
        \Throwable $error,
    ): void {
        $this->logger?->log(
            \Hacklar\LogLevel::ERROR,
            $message,
            dict['job_id' => $job->id, 'exception' => \get_class($error)],
        );
    }
}
