namespace Laravel\Task;

final class TaskContext {
    private bool $cancelled = false;
    private int $next = 0;
    private dict<int, Awaitable<void>> $timers = dict[];
    public function check(): void {
        if ($this->cancelled)
            throw new \Laravel\Task\TaskCancelled('Task cancelled');
    }
    public function cancel(): void {
        $this->cancelled = true;
        foreach ($this->timers as $timer)
            if (!\HH\Asio\has_finished($timer))
                \HH\Asio\cancel(
                    $timer,
                    new \Laravel\Task\TaskCancelled('Task cancelled'),
                );
    }
    public async function pause(int $milliseconds): Awaitable<void> {
        $this->check();
        invariant(
            $milliseconds >= 0 &&
                $milliseconds <= \HH\Lib\Math\int_div(\PHP_INT_MAX, 1000),
            'Invalid task duration',
        );
        $key = $this->next;
        $this->next++;
        $timer = \HH\SleepWaitHandle::create($milliseconds * 1000);
        $this->timers[$key] = $timer;
        try {
            await $timer;
        } finally {
            unset($this->timers[$key]);
        }
        $this->check();
    }
}
