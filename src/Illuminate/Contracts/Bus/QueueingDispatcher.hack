namespace Illuminate\Contracts\Bus;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Preserve the Laravel queueing bus contract. */
interface QueueingDispatcher extends Dispatcher {
    public function dispatchToQueue(
        \Hacklar\QueuedCommand $command,
    ): Awaitable<string>;
}
