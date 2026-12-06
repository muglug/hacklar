namespace Hacklar;
// Each action waits for its predecessor, including a failed one.
final class SerialQueue {
    private ?Awaitable<void> $tail = null;

    private static async function settle<T>(
        Awaitable<T> $work,
    ): Awaitable<void> {
        try {
            await $work;
        } catch (\Throwable $_) {
        }
    }

    private static async function after<T>(
        ?Awaitable<void> $previous,
        (function(): Awaitable<T>) $work,
    ): Awaitable<T> {
        await \HH\RescheduleWaitHandle::create(
            \HH\RescheduleWaitHandle::QUEUE_DEFAULT,
            0,
        );
        if ($previous is nonnull) await $previous;
        return await $work();
    }

    public function run<T>((function(): Awaitable<T>) $work): Awaitable<T> {
        $next = self::after($this->tail, $work);
        $this->tail = self::settle($next);
        return $next;
    }
}
