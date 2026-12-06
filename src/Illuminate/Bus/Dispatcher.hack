namespace Illuminate\Bus;

use type Illuminate\Contracts\Bus\{Command, DispatchResult};
use type Illuminate\Contracts\Bus\QueueingDispatcher;
use type Hacklar\{JobQueue, QueuedCommand, Transaction};

type QueueResolver = (function(?string, ?string): JobQueue);

final class Dispatcher implements QueueingDispatcher {
    public function __construct(private ?QueueResolver $queueResolver = null) {}

    public async function dispatch<T>(
        Command<T> $command,
    ): Awaitable<DispatchResult<T>> {
        if ($command is QueuedCommand) {
            return shape('job_id' => await $this->dispatchToQueue($command));
        }
        return shape('result' => await $this->dispatchNow($command));
    }

    public async function dispatchSync<T>(
        Command<T> $command,
        ?Transaction $transaction = null,
    ): Awaitable<?T> {
        if ($command is QueuedCommand) {
            $entry = $command->entry;
            await $this->queueFor($command)
                ->dispatchSync($entry['name'], $entry['payload'], $transaction);
            return null;
        }
        return await $this->dispatchNow($command);
    }

    public function dispatchNow<T>(
        (function(): Awaitable<T>) $command,
    ): Awaitable<T> {
        return $command();
    }

    public function dispatchToQueue(QueuedCommand $command): Awaitable<string> {
        $entry = $command->entry;
        return $this->queueFor($command)
            ->push($entry['name'], $entry['payload'], $entry['delay'] ?? 0);
    }

    private function queueFor(QueuedCommand $command): JobQueue {
        $resolve = $this->queueResolver;
        if ($resolve is null) {
            throw new \RuntimeException(
                'A queue resolver is required to dispatch a queued command.',
            );
        }
        return $resolve($command->connection, $command->queue);
    }
}
