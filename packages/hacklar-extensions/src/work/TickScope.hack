namespace Hacklar;

final class TickScope {
    private \Laravel\Task\TaskContext $timers;
    private bool $active = true;

    public function __construct(
        public \Hacklar\TickHost $host,
        public \Illuminate\Container\Container $services,
    ) {
        $this->timers = new \Laravel\Task\TaskContext();
    }

    public function running(): bool {
        return $this->active;
    }

    public function stop(): void {
        if (!$this->active) return;
        $this->active = false;
        $this->timers->cancel();
    }

    public function pause(int $milliseconds): Awaitable<void> {
        return $this->timers->pause($milliseconds);
    }
}
