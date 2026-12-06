namespace Hacklar;

use namespace HH\Lib\{C, Regex, Str, Vec};
final class CronExpression {
    private vec<keyset<int>> $allowed = vec[];
    private bool $eitherDay;
    private \DateTimeZone $zone;
    public function __construct(string $expression, string $timezone) {
        $this->zone = new \DateTimeZone($timezone);
        $parts =
            Vec\filter(Str\split(Str\trim($expression), ' '), $s ==> $s !== '');
        invariant(C\count($parts) === 5, 'Expected five cron fields');
        $this->eitherDay = !Str\starts_with($parts[2], '*') &&
            !Str\starts_with($parts[4], '*');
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
        invariant(
            Regex\matches($text, re'/^[0-9]{1,2}$/D'),
            'Invalid cron value',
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
            invariant(
                Regex\matches($step, re'/^[1-9][0-9]?$/D'),
                'Invalid cron step',
            );
            $start = $low;
            $end = $high;
            if ($parts[0] !== '*') {
                $range = Str\split($parts[0], '-', 2);
                $start = self::number($range[0], $i);
                $end = isset($range[1])
                    ? self::number($range[1], $i)
                    : (isset($parts[1]) ? $high : $start);
            }
            invariant(
                $start >= $low && $end <= $high && $end >= $start,
                'Cron range is outside field limits',
            );
            for ($n = $start; $n <= $end; $n += (int)$step)
                $set[] = $i === 4 && $n === 7 ? 0 : $n;
        }
        return $set;
    }
    public function matches(int $timestamp): bool {
        $date = (new \DateTimeImmutable('@'.(string)$timestamp))->setTimezone(
            $this->zone,
        );
        $values = Str\split($date->format('i G j n w') as string, ' ');
        $matches = vec[];
        foreach ($this->allowed as $i => $set)
            $matches[] = C\contains($set, (int)$values[$i]);
        return $matches[0] &&
            $matches[1] &&
            $matches[3] &&
            (
                $this->eitherDay
                    ? ($matches[2] || $matches[4])
                    : ($matches[2] && $matches[4])
            );
    }
}
