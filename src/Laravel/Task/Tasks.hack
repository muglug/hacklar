namespace Laravel\Task;

use namespace HH\Lib\{Async, Dict};
final class TaskCancelled extends \Exception {}
final class TaskTimeout extends \RuntimeException {}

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

final abstract class Tasks {
    public static async function first<T>(
        vec<(function(\Laravel\Task\TaskContext): Awaitable<T>)> $work,
    ): Awaitable<T> {
        invariant(!\HH\Lib\C\is_empty($work), 'Expected at least one task');
        $context = new \Laravel\Task\TaskContext();
        try {
            $pending = \HH\Lib\Vec\map($work, $start ==> $start($context));
            $signals = vec[];
            foreach ($pending as $index => $task)
                $signals[] = async {
                    try {
                        await $task;
                    } catch (\Throwable $_) {
                    }
                    return $index;
                };
            $completed = await Async\Poll::from($signals)->next();
            invariant($completed is nonnull, 'No task completed');
            return await $pending[$completed[1]];
        } finally {
            $context->cancel();
        }
    }
    public static function timeout<T>(
        int $milliseconds,
        (function(\Laravel\Task\TaskContext): Awaitable<T>) $work,
    ): Awaitable<T> {
        return self::first(vec[
            async (\Laravel\Task\TaskContext $context) ==> {
                await $context->pause($milliseconds);
                throw new \Laravel\Task\TaskTimeout('Task deadline exceeded');
            },
            $work,
        ]);
    }

    // Closures let the semaphore limit when work starts, including synchronous
    // setup before the first await. The returned dict preserves input order.
    public static async function run<Tk as arraykey, T>(
        dict<Tk, (function(): Awaitable<T>)> $work,
        int $limit,
    ): Awaitable<dict<Tk, T>> {
        invariant($limit > 0, 'Task concurrency must be positive');
        $semaphore = new Async\Semaphore<(function(): Awaitable<T>), T>(
            $limit,
            async $start ==> await $start(),
        );
        return await Dict\map_async(
            $work,
            $start ==> $semaphore->waitForAsync($start),
        );
    }
}
