namespace Illuminate\Support;

use namespace HH\Lib\{Math, Str};

/**
 * Laravel's delay helpers. A delay is a DateTimeInterface (an absolute
 * time), a DateInterval (relative to now) or a number of seconds.
 */
trait InteractsWithTime {
    // Seconds from now until the delay, never negative for a time.
    protected function secondsUntil(mixed $delay): int {
        $delay = $this->parseDateInterval($delay);
        return $delay is \DateTimeInterface
            ? Math\maxva(0, (int)$delay->getTimestamp() - $this->currentTime())
            : self::delaySeconds($delay);
    }

    // The Unix timestamp at which the delay ends.
    protected function availableAt(mixed $delay = 0): int {
        $delay = $this->parseDateInterval($delay);
        return $delay is \DateTimeInterface
            ? (int)$delay->getTimestamp()
            : $this->currentTime() + self::delaySeconds($delay);
    }

    // Turns a DateInterval into the time it ends; other delays pass through.
    protected function parseDateInterval(mixed $delay): mixed {
        if ($delay is \DateInterval)
            return (new \DateTimeImmutable('@'.$this->currentTime()))
                ->add($delay);
        return $delay;
    }

    protected function currentTime(): int {
        return \time();
    }

    // "12.34ms" under a second, otherwise short units such as "1m 5s 20ms".
    protected function runTimeForHumans(
        float $startTime,
        ?float $endTime = null,
    ): string {
        $endTime ??= (float)\microtime(true);
        $runTime = ($endTime - $startTime) * 1000;
        if ($runTime <= 1000) return Str\format_number($runTime, 2).'ms';
        $remaining = (int)Math\round($runTime);
        $parts = vec[];
        foreach (
            vec[
                tuple('d', 86400000),
                tuple('h', 3600000),
                tuple('m', 60000),
                tuple('s', 1000),
                tuple('ms', 1),
            ] as list($unit, $size)
        ) {
            $count = Math\int_div($remaining, $size);
            $remaining -= $count * $size;
            if ($count > 0) $parts[] = $count.$unit;
        }
        return Str\join($parts, ' ');
    }

    private static function delaySeconds(mixed $delay): int {
        if ($delay is int) return $delay;
        if ($delay is float) return (int)$delay;
        if ($delay is string && \is_numeric($delay)) return (int)$delay;
        invariant($delay is null, 'Unsupported delay');
        return 0;
    }
}
