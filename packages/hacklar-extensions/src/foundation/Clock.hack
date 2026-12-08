namespace Hacklar;
// Each application or test owns its clock. Changing a frozen clock never
// changes the process timezone or the time observed by another application.
final class Clock {
    private \DateTimeZone $zone;
    public function __construct(
        string $timezone = 'UTC',
        private ?int $frozen = null,
    ) {
        $this->zone = new \DateTimeZone($timezone);
    }
    // Microseconds past the frozen second, for stores that compare
    // expiry with sub-second precision as Carbon's test clock allows.
    private int $fraction = 0;

    // Whether the clock is frozen, so waits advance it instead of sleeping.
    public function isFrozen(): bool {
        return $this->frozen is nonnull;
    }

    public function timestamp(): int {
        return $this->frozen ?? \time();
    }

    public static function systemMicroseconds(): int {
        return (int)(\microtime(true) * 1000000.0);
    }

    public function microseconds(): int {
        $seconds = $this->frozen;
        if ($seconds is null) return self::systemMicroseconds();
        $bound = \HH\Lib\Math\int_div(\PHP_INT_MAX, 1000000);
        invariant(
            $seconds >= -$bound && $seconds <= $bound,
            'Clock exceeds the microsecond range',
        );
        return $seconds * 1000000 + $this->fraction;
    }

    // The current time in seconds with microsecond precision.
    public function preciseTimestamp(): float {
        $seconds = $this->frozen;
        if ($seconds is null) return (float)\microtime(true);
        return (float)$seconds + (float)$this->fraction / 1000000.0;
    }
    // Carbon's setTestNow: freeze the clock at the time, to the
    // microsecond, or let it run again with null.
    public function setTestNow(?\DateTimeInterface $now = null): void {
        if ($now is null) {
            $this->frozen = null;
            $this->fraction = 0;
            return;
        }
        $this->frozen = (int)$now->getTimestamp();
        $this->fraction = (int)$now->format('u');
    }

    // The current time to the microsecond, in the clock's zone.
    public function preciseNow(): \DateTimeImmutable {
        $micro = $this->microseconds();
        $seconds = \HH\Lib\Math\int_div($micro, 1000000);
        $fraction = $micro - $seconds * 1000000;
        if ($fraction < 0) {
            $seconds--;
            $fraction += 1000000;
        }
        return (
            \DateTimeImmutable::createFromFormat(
                'U.u',
                (string)$seconds.
                '.'.
                \HH\Lib\Str\pad_left((string)$fraction, 6, '0'),
            ) as \DateTimeImmutable
        )->setTimezone($this->zone);
    }

    public function now(): \DateTimeImmutable {
        return (
            new \DateTimeImmutable('@'.(string)$this->timestamp())
        )->setTimezone($this->zone);
    }
    public function today(): \DateTimeImmutable {
        return $this->now()->setTime(0, 0);
    }
    public function parse(string $value, string $format): \DateTimeImmutable {
        $date = \DateTimeImmutable::createFromFormat(
            '!'.$format,
            $value,
            $this->zone,
        );
        invariant(
            $date is \DateTimeImmutable && $date->format($format) === $value,
            'Invalid date',
        );
        return $date;
    }
    public function advance(int $seconds): void {
        invariant($this->frozen is nonnull, 'Can only advance a frozen clock');
        $this->frozen += $seconds;
    }

    // Moves a frozen clock by a signed number of microseconds.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Tests move frozen clocks by sub-second steps, as Carbon test times do. */
    public function advanceMicroseconds(int $microseconds): void {
        $frozen = $this->frozen;
        invariant($frozen is nonnull, 'Can only advance a frozen clock');
        $total = $this->fraction + $microseconds;
        $carry = \HH\Lib\Math\floor((float)$total / 1000000.0);
        $this->frozen = $frozen + (int)$carry;
        $this->fraction = $total - (int)$carry * 1000000;
    }
}
