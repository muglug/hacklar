namespace Hacklar;

final class TypedJob<T as nonnull> {
    public function __construct(
        public string $name,
        public \Hacklar\JobPayload<T> $input,
    ) {}

    public function entry(T $input): \Hacklar\QueueEntry {
        return shape(
            'name' => $this->name,
            'payload' => $this->input->encode($input),
        );
    }

    public function command(
        T $input,
        ?string $connection = null,
        ?string $queue = null,
        int $delay = 0,
    ): \Hacklar\QueuedCommand {
        return new \Hacklar\QueuedCommand(
            shape(
                'name' => $this->name,
                'payload' => $this->input->encode($input),
                'delay' => $delay,
            ),
            $connection,
            $queue,
        );
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Applications can delay typed jobs. */
    public function push(
        \Hacklar\JobQueue $jobs,
        T $input,
        int $delay = 0,
    ): Awaitable<string> {
        return $jobs->push($this->name, $this->input->encode($input), $delay);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Applications can use the delivery ID. */
    public function enqueue(
        \Hacklar\JobQueue $jobs,
        \Hacklar\Executor $db,
        T $input,
        int $at,
    ): Awaitable<string> {
        return
            $jobs->enqueue($db, $this->name, $this->input->encode($input), $at);
    }

    public function dispatchSync(
        \Hacklar\JobQueue $jobs,
        T $input,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<void> {
        return
            $jobs->dispatchSync($this->name, $this->input->encode($input), $tx);
    }
}
