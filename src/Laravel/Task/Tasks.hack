namespace Laravel\Task;

use namespace HH\Lib\{Async, Dict};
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
