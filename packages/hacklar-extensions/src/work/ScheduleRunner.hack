namespace Hacklar;
final class ScheduleRunner {
    const string INTERRUPT_KEY = 'schedule:interrupt';

    public function __construct(
        private \Hacklar\Clock $clock,
        private \Illuminate\Contracts\Cache\Store $signals,
        private ?(function(int): Awaitable<void>) $pause = null,
    ) {}

    public async function signal(): Awaitable<?string> {
        return (await $this->signals->get(self::INTERRUPT_KEY)) as ?string;
    }

    public async function interruptedSince(?string $original): Awaitable<bool> {
        $signal = await $this->signal();
        return $signal is nonnull && $signal !== $original;
    }

    public async function interrupt(): Awaitable<void> {
        await $this->signals
            ->put(self::INTERRUPT_KEY, \Hacklar\Identifiers::uuid4(), 86400);
    }

    // The first tick reports whether a sub-minute task is eligible to repeat.
    public async function runMinute(
        bool $hasSubMinuteTasks,
        (function(int, bool): Awaitable<bool>) $tick,
    ): Awaitable<void> {
        $signal = null;
        if ($hasSubMinuteTasks) $signal = await $this->signal();
        $start = $this->clock->microseconds();
        invariant($start >= 0, 'Expected a nonnegative schedule clock');
        $seconds = \HH\Lib\Math\int_div($start, 1000000);
        $minute = $seconds - $seconds % 60;
        $end = $minute + 60;
        $deadline = \clock_gettime_ns(\CLOCK_MONOTONIC) +
            (($end - $seconds) * 1000000 - $start % 1000000) * 1000;
        $repeat = await $tick($seconds, false);
        if (!$hasSubMinuteTasks || !$repeat) return;

        $lastTick = $seconds;
        $pause = $this->pause ?? \HH\Asio\usleep<>;
        while (true) {
            $now = $this->clock->microseconds();
            $seconds = \HH\Lib\Math\int_div($now, 1000000);
            if ($seconds < $minute || $seconds >= $end) return;
            $remaining = \HH\Lib\Math\int_div(
                $deadline - \clock_gettime_ns(\CLOCK_MONOTONIC),
                1000,
            );
            if ($remaining <= 0) return;
            await $pause(
                \HH\Lib\Math\minva($remaining, 1000000 - $now % 1000000),
            );
            if (await $this->interruptedSince($signal)) return;
            $seconds = $this->clock->timestamp();
            if (
                $seconds >= $end ||
                \clock_gettime_ns(\CLOCK_MONOTONIC) >= $deadline
            )
                return;
            if ($seconds <= $lastTick) continue;
            $lastTick = $seconds;
            await $tick($seconds, true);
        }
    }
}
