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
        return $seconds * 1000000;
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
}
