namespace Illuminate\Support;

use namespace HH\Lib\{C, Math, Str, Vec};
use type HackCompat\Testing\Assert;

// How long to sleep: a number of the unit named next, or an interval.
case type SleepDuration = num | \DateInterval;

// The moment Sleep::until() waits for: a Unix timestamp (numeric string
// included) or a date.
case type SleepUntil = num | string | \DateTimeInterface;

// What when() and unless() take: a flag, or a callback given the sleep.
case type SleepCondition = bool | (function(Sleep): bool);

/**
 * Laravel's Sleep, with durations kept as whole microseconds (Laravel keeps
 * a CarbonInterval; $duration here is its totalMicroseconds).
 *
 * Laravel sleeps in the destructor, so Sleep::for(1)->second() sleeps when
 * the statement ends. Hack has no dependable destructor and sleeping is
 * asynchronous, so the sleep happens when goodnight() or then() is awaited:
 * await Sleep::for(1)->second()->goodnight(). A faked sleep is recorded
 * there too, and whenFakingSleep() callbacks are async. HHVM's
 * DateInterval has no fractional seconds, so an interval counts whole
 * seconds, and its days, hours, minutes and seconds (not its
 * months or years). Laravel's Macroable and syncWithCarbon() are left out (no
 * __call, no Carbon); until() measures from microtime(). Failed assertions
 * throw PHPUnit-style AssertionFailedErrors, as Laravel's do.
 */
final class Sleep {
    // Callbacks run with each faked sleep's duration in microseconds.
    public static vec<(function(int): Awaitable<void>)> $fakeSleepCallbacks =
        vec[];

    // The duration in microseconds.
    public int $duration = 0;

    // Keeps sleeping while it returns true; by default the sleep runs once.
    public ?(function(): bool) $while = null;

    protected ?num $pending = null;

    protected static bool $fake = false;

    // Faked sleeps, in microseconds.
    protected static vec<int> $sequence = vec[];

    protected bool $shouldSleep = true;

    protected bool $alreadySlept = false;

    public function __construct(SleepDuration $duration) {
        $this->duration($duration);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function for(SleepDuration $duration): this {
        return new static($duration);
    }

    // Sleep until the given time; a time already past sleeps for zero.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function until(SleepUntil $timestamp): this {
        if ($timestamp is \DateTimeInterface) {
            $target = (float)$timestamp->format('U.u');
        } else if ($timestamp is string) {
            if (!\is_numeric($timestamp))
                throw new \InvalidArgumentException(
                    'The timestamp ['.$timestamp.'] is not numeric.',
                );
            $target = (float)$timestamp;
        } else {
            $target = (float)$timestamp;
        }
        $seconds = $target - (float)\microtime(true);
        return (new static($seconds < 0.0 ? 0 : $seconds))->seconds();
    }

    // Laravel's Sleep::usleep(): a sleep of the given microseconds.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function usleep(int $duration): this {
        return (new static($duration))->microseconds();
    }

    // Laravel's Sleep::sleep(): a sleep of the given seconds.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function sleep(num $duration): this {
        return (new static($duration))->seconds();
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected function duration(SleepDuration $duration): this {
        if ($duration is \DateInterval) {
            $microseconds = (
                ($duration->d * 86400) +
                ($duration->h * 3600) +
                ($duration->i * 60) +
                $duration->s
            ) *
                1000000;
            if ($duration->invert === 1) $microseconds = -$microseconds;
            $this->duration = $microseconds < 0 ? 0 : $microseconds;
            $this->pending = null;
        } else {
            $this->duration = 0;
            $this->pending = $duration;
        }
        return $this;
    }

    public function minutes(): this {
        return $this->add(60000000);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function minute(): this {
        return $this->minutes();
    }

    public function seconds(): this {
        return $this->add(1000000);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function second(): this {
        return $this->seconds();
    }

    public function milliseconds(): this {
        return $this->add(1000);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function millisecond(): this {
        return $this->milliseconds();
    }

    public function microseconds(): this {
        return $this->add(1);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function microsecond(): this {
        return $this->microseconds();
    }

    // Add another duration, in the unit named next.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function and(num $duration): this {
        $this->pending = $duration;
        return $this;
    }

    public function while((function(): bool) $callback): this {
        $this->while = $callback;
        return $this;
    }

    // Sleep, then return the callback's result.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function then<T>(
        (function(): Awaitable<T>) $then,
    ): Awaitable<T> {
        await $this->goodnight();
        $this->alreadySlept = true;
        return await $then();
    }

    // Laravel's goodnight(), which its destructor calls: sleep, or record
    // the sleep while faking. A sleep happens once.
    public async function goodnight(): Awaitable<void> {
        if ($this->alreadySlept || !$this->shouldSleep) return;
        if ($this->pending is nonnull)
            throw new \RuntimeException('Unknown duration unit.');
        $this->alreadySlept = true;
        if (static::$fake) {
            static::$sequence[] = $this->duration;
            foreach (static::$fakeSleepCallbacks as $callback)
                await $callback($this->duration);
            return;
        }
        $while = $this->while;
        $once = new \HH\Lib\Ref(true);
        $while ??= () ==> {
            $again = $once->value;
            $once->value = false;
            return $again;
        };
        while ($while()) {
            if ($this->duration > 0) await \HH\Asio\usleep($this->duration);
        }
    }

    protected function add(int $unit): this {
        $this->duration += (int)($this->pullPending() * $unit);
        return $this;
    }

    protected function pullPending(): num {
        $pending = $this->pending;
        if ($pending is null) {
            $this->shouldNotSleep();
            throw new \RuntimeException('No duration specified.');
        }
        $this->pending = null;
        return $pending < 0 ? 0 : $pending;
    }

    // Fake sleeping: record each sleep instead.
    public static function fake(bool $value = true): void {
        static::$fake = $value;
        static::$sequence = vec[];
        static::$fakeSleepCallbacks = vec[];
    }

    // Assert a faked sleep of microseconds passing the check happened the
    // given number of times.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function assertSlept(
        (function(int): bool) $expected,
        int $times = 1,
    ): void {
        $count = C\count(Vec\filter(static::$sequence, $expected));
        Assert::assertSame(
            $times,
            $count,
            'The expected sleep was found ['.
            $count.
            '] times instead of ['.
            $times.
            '].',
        );
    }

    public static function assertSleptTimes(int $expected): void {
        $count = C\count(static::$sequence);
        Assert::assertSame(
            $expected,
            $count,
            'Expected ['.$expected.'] sleeps but found ['.$count.'].',
        );
    }

    // Assert the faked sleeps match the given sleeps in order; a null
    // entry matches any sleep. The given sleeps are not recorded.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function assertSequence(vec<?Sleep> $sequence): void {
        try {
            static::assertSleptTimes(C\count($sequence));
            foreach ($sequence as $index => $expected) {
                if ($expected is null) continue;
                $actual = static::$sequence[$index];
                Assert::assertTrue(
                    $expected->shouldNotSleep()->duration === $actual,
                    Str\format(
                        'Expected sleep duration of [%s] but actually slept for [%s].',
                        self::forHumans($expected->duration),
                        self::forHumans($actual),
                    ),
                );
            }
        } finally {
            foreach ($sequence as $expected)
                $expected?->shouldNotSleep();
        }
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function assertNeverSlept(): void {
        static::assertSleptTimes(0);
    }

    // Assert every faked sleep was for zero time.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function assertInsomniac(): void {
        foreach (static::$sequence as $duration)
            Assert::assertSame(
                0,
                $duration,
                'Unexpected sleep duration of ['.
                self::forHumans($duration).
                '] found.',
            );
    }

    protected function shouldNotSleep(): this {
        $this->shouldSleep = false;
        return $this;
    }

    public function when(SleepCondition $condition): this {
        $this->shouldSleep =
            $condition is bool ? $condition : $condition($this);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function unless(SleepCondition $condition): this {
        return
            $this->when(!($condition is bool ? $condition : $condition($this)));
    }

    // Run the callback with each faked sleep's microseconds. The callback
    // is async, so it can await the work a test does between sleeps.
    public static function whenFakingSleep(
        (function(int): Awaitable<void>) $callback,
    ): void {
        static::$fakeSleepCallbacks[] = $callback;
    }

    // CarbonInterval's cascade()->forHumans() down to microseconds:
    // "1 second 5 microseconds".
    private static function forHumans(int $microseconds): string {
        if ($microseconds === 0) return '0 microseconds';
        $parts = vec[];
        foreach (
            vec[
                tuple('day', 86400000000),
                tuple('hour', 3600000000),
                tuple('minute', 60000000),
                tuple('second', 1000000),
                tuple('millisecond', 1000),
                tuple('microsecond', 1),
            ] as list($unit, $size)
        ) {
            $count = Math\int_div($microseconds, $size);
            $microseconds -= $count * $size;
            if ($count > 0)
                $parts[] = $count.' '.$unit.($count === 1 ? '' : 's');
        }
        return Str\join($parts, ' ');
    }
}
