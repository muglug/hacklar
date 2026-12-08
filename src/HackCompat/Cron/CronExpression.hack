namespace HackCompat\Cron;

use namespace HH\Lib\{C, Regex, Str, Vec};

/**
 * Stands in for dragonmantank/cron-expression, which Laravel's scheduler
 * uses to test and step five-field cron expressions. Fields take `*`,
 * numbers, ranges, steps, lists, `?` (as `*`) and month and weekday names;
 * the @yearly, @annually, @monthly, @weekly, @daily, @midnight and @hourly
 * aliases are expanded. The library's `L`, `W` and `#` modifiers are not
 * supported. As in cron, when both the day-of-month and day-of-week fields
 * are restricted, a date matching either one is due.
 */
final class CronExpression {
    const dict<string, string> MAPPINGS = dict[
        '@yearly' => '0 0 1 1 *',
        '@annually' => '0 0 1 1 *',
        '@monthly' => '0 0 1 * *',
        '@weekly' => '0 0 * * 0',
        '@daily' => '0 0 * * *',
        '@midnight' => '0 0 * * *',
        '@hourly' => '0 * * * *',
    ];

    private vec<keyset<int>> $allowed = vec[];
    private bool $eitherDay;
    private string $expression;

    public function __construct(string $expression) {
        $expression = Str\trim($expression);
        $this->expression =
            self::MAPPINGS[Str\lowercase($expression)] ?? $expression;
        $parts = Vec\filter(
            Regex\split($this->expression, re'/\s+/'),
            $part ==> $part !== '',
        );
        if (C\count($parts) !== 5)
            throw new \InvalidArgumentException(
                $expression.' is not a valid CRON expression',
            );
        $this->eitherDay =
            !self::isWildcard($parts[2]) && !self::isWildcard($parts[4]);
        $ranges = vec[
            tuple(0, 59),
            tuple(0, 23),
            tuple(1, 31),
            tuple(1, 12),
            tuple(0, 7),
        ];
        foreach ($parts as $i => $part) {
            list($low, $high) = $ranges[$i];
            $this->allowed[] = self::field($part, $low, $high, $i);
        }
    }

    public function getExpression(): string {
        return $this->expression;
    }

    // Whether the expression accepts the minute of $currentTime, read in
    // $timeZone when one is given and otherwise in the date's own zone.
    public function isDue(
        \DateTimeInterface $currentTime,
        ?string $timeZone = null,
    ): bool {
        return $this->matches(self::localize($currentTime, $timeZone));
    }

    // The $nth run after $currentTime (or at it, when $allowCurrentDate),
    // in $timeZone when one is given.
    public function getNextRunDate(
        \DateTimeInterface $currentTime,
        int $nth = 0,
        bool $allowCurrentDate = false,
        ?string $timeZone = null,
    ): \DateTimeImmutable {
        return $this->getRunDate(
            $currentTime,
            $nth,
            false,
            $allowCurrentDate,
            $timeZone,
        );
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] dragonmantank/cron-expression API. */
    public function getPreviousRunDate(
        \DateTimeInterface $currentTime,
        int $nth = 0,
        bool $allowCurrentDate = false,
        ?string $timeZone = null,
    ): \DateTimeImmutable {
        return $this->getRunDate(
            $currentTime,
            $nth,
            true,
            $allowCurrentDate,
            $timeZone,
        );
    }

    private function getRunDate(
        \DateTimeInterface $currentTime,
        int $nth,
        bool $invert,
        bool $allowCurrentDate,
        ?string $timeZone,
    ): \DateTimeImmutable {
        $date = self::localize($currentTime, $timeZone);
        $date =
            $date->setTime((int)$date->format('G'), (int)$date->format('i'));
        if (!$allowCurrentDate || !$this->matches($date))
            $date = self::step($date, $invert);
        $found = -1;
        // Five years covers every satisfiable expression, February 29th
        // included.
        for ($i = 0; $i < 100000; $i++) {
            $miss = $this->firstMismatch($date);
            if ($miss === -1) {
                $found++;
                if ($found === $nth) return $date;
                $date = self::step($date, $invert);
                continue;
            }
            $date = self::skip($date, $miss, $invert);
        }
        throw new \RuntimeException(
            'Impossible CRON expression '.$this->expression,
        );
    }

    private static function localize(
        \DateTimeInterface $date,
        ?string $timeZone,
    ): \DateTimeImmutable {
        $immutable = \DateTimeImmutable::createFromFormat(
            'U',
            (string)$date->getTimestamp(),
        ) as \DateTimeImmutable;
        $zone = $timeZone is null
            ? ($date->getTimezone() as \DateTimeZone)
            : new \DateTimeZone($timeZone);
        return $immutable->setTimezone($zone);
    }

    private static function step(
        \DateTimeImmutable $date,
        bool $invert,
    ): \DateTimeImmutable {
        return $date->modify($invert ? '-1 minute' : '+1 minute');
    }

    // Moves past the whole unit (month, day, hour or minute) that failed.
    private static function skip(
        \DateTimeImmutable $date,
        int $field,
        bool $invert,
    ): \DateTimeImmutable {
        $year = (int)$date->format('Y');
        $month = (int)$date->format('n');
        $hour = (int)$date->format('G');
        if ($field === 3) {
            if ($invert)
                return $date->setDate($year, $month, 1)
                    ->setTime(0, 0)
                    ->modify('-1 minute');
            return $date->setDate($year, $month, 1)
                ->setTime(0, 0)
                ->modify('+1 month');
        }
        if ($field === 2 || $field === 4) {
            if ($invert) return $date->setTime(0, 0)->modify('-1 minute');
            return $date->setTime(0, 0)->modify('+1 day');
        }
        if ($field === 1) {
            if ($invert) return $date->setTime($hour, 0)->modify('-1 minute');
            return $date->setTime($hour, 0)->modify('+1 hour');
        }
        return self::step($date, $invert);
    }

    private function matches(\DateTimeImmutable $date): bool {
        return $this->firstMismatch($date) === -1;
    }

    // The coarsest field the date fails (month, day, hour, minute), or -1.
    private function firstMismatch(\DateTimeImmutable $date): int {
        $values = Vec\map(
            Str\split($date->format('i G j n w') as string, ' '),
            $value ==> (int)$value,
        );
        $hits = Vec\map_with_key(
            $this->allowed,
            ($i, $set) ==> C\contains_key($set, $values[$i]),
        );
        if (!$hits[3]) return 3;
        $day =
            $this->eitherDay ? ($hits[2] || $hits[4]) : ($hits[2] && $hits[4]);
        if (!$day) return 2;
        if (!$hits[1]) return 1;
        if (!$hits[0]) return 0;
        return -1;
    }

    private static function isWildcard(string $part): bool {
        return Str\starts_with($part, '*') || Str\starts_with($part, '?');
    }

    private static function number(string $text, int $i): int {
        $names = $i === 3
            ? vec[
                'jan',
                'feb',
                'mar',
                'apr',
                'may',
                'jun',
                'jul',
                'aug',
                'sep',
                'oct',
                'nov',
                'dec',
            ]
            : (
                $i === 4
                    ? vec['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat']
                    : vec[]
            );
        foreach ($names as $key => $name)
            if (Str\lowercase($text) === $name)
                return $i === 3 ? $key + 1 : $key;
        if (!Regex\matches($text, re'/^[0-9]{1,2}$/D'))
            throw new \InvalidArgumentException(
                'Invalid CRON field value '.$text,
            );
        return (int)$text;
    }

    private static function field(
        string $part,
        int $low,
        int $high,
        int $i,
    ): keyset<int> {
        $set = keyset[];
        foreach (Str\split($part, ',') as $entry) {
            $parts = Str\split($entry, '/', 2);
            $step = $parts[1] ?? '1';
            if (!Regex\matches($step, re'/^[1-9][0-9]?$/D'))
                throw new \InvalidArgumentException('Invalid CRON step '.$step);
            $start = $low;
            $end = $high;
            if ($parts[0] !== '*' && $parts[0] !== '?') {
                $range = Str\split($parts[0], '-', 2);
                $start = self::number($range[0], $i);
                $end = isset($range[1])
                    ? self::number($range[1], $i)
                    : (isset($parts[1]) ? $high : $start);
            }
            if ($start < $low || $end > $high || $end < $start)
                throw new \InvalidArgumentException(
                    'CRON range '.$entry.' is outside the field limits',
                );
            for ($n = $start; $n <= $end; $n += (int)$step)
                $set[] = $i === 4 && $n === 7 ? 0 : $n;
        }
        return $set;
    }
}
