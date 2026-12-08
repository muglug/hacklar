namespace Illuminate\Contracts\Bus;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Preserve the Laravel queueing bus contract. */
interface QueueingDispatcher extends Dispatcher {
    // Attempt to find the batch with the given ID.
    public function findBatch(
        string $batchId,
    ): Awaitable<?\Illuminate\Bus\Batch>;

    // Create a new batch of queueable jobs.
    public function batch(
        vec<\Illuminate\Bus\BatchJob> $jobs,
    ): \Illuminate\Bus\PendingBatch;

    // Dispatch a command to its appropriate handler behind a queue.
    public function dispatchToQueue(
        \Hacklar\QueuedCommand $command,
    ): Awaitable<string>;
}
