namespace Illuminate\Console\Scheduling;

use namespace HH\Lib\{C, Regex, Str, Vec};

// A cron field value: a number, an expression such as '*/10', or a list.
case type CronFieldValue = int | string | vec<arraykey>;

// Laravel's daysOfMonth() takes the days as arguments or as one list.
case type DaysOfMonth = int | vec<int>;

/**
 * Laravel's frequency methods. Each one rewrites a field of the cron
 * expression. The between() filters read the event's own timezone and
 * clock when they run; Laravel captures the time when the filter is
 * defined. lastDayOfMonth() reads the month from the host's clock.
 * Macros are not ported.
 */
trait ManagesFrequencies {
    use ManagesAttributes;

    // The current time, from the host's clock.
    abstract public function currentTime(): \DateTimeImmutable;

    public function cron(string $expression): this {
        $this->expression = $expression;
        return $this;
    }

    public function between(string $startTime, string $endTime): this {
        return $this->when(self::inTimeInterval($startTime, $endTime));
    }

    public function unlessBetween(string $startTime, string $endTime): this {
        return $this->skip(self::inTimeInterval($startTime, $endTime));
    }

    private static function inTimeInterval(
        string $startTime,
        string $endTime,
    ): ScheduledEventFilter {
        return async (Event $event) ==> {
            $now = $event->currentTime();
            $timezone = $event->timezone;
            if ($timezone is nonnull)
                $now = $now->setTimezone(new \DateTimeZone($timezone));
            $start = $now->modify($startTime);
            $end = $now->modify($endTime);
            if ($end < $start) {
                if ($start > $now) {
                    $start = $start->modify('-1 day');
                } else {
                    $end = $end->modify('+1 day');
                }
            }
            return $now >= $start && $now <= $end;
        };
    }

    public function everySecond(): this {
        return $this->repeatEvery(1);
    }

    public function everyTwoSeconds(): this {
        return $this->repeatEvery(2);
    }

    public function everyFiveSeconds(): this {
        return $this->repeatEvery(5);
    }

    public function everyTenSeconds(): this {
        return $this->repeatEvery(10);
    }

    public function everyFifteenSeconds(): this {
        return $this->repeatEvery(15);
    }

    public function everyTwentySeconds(): this {
        return $this->repeatEvery(20);
    }

    public function everyThirtySeconds(): this {
        return $this->repeatEvery(30);
    }

    protected function repeatEvery(int $seconds): this {
        if ($seconds <= 0)
            throw new \InvalidArgumentException(
                'The seconds ['.(string)$seconds.'] must be greater than zero.',
            );
        if (60 % $seconds !== 0)
            throw new \InvalidArgumentException(
                'The seconds ['.
                (string)$seconds.
                '] are not evenly divisible by 60.',
            );
        $this->repeatSeconds = $seconds;
        return $this->everyMinute();
    }

    public function everyMinute(): this {
        return $this->spliceIntoPosition(1, '*');
    }

    public function everyTwoMinutes(): this {
        return $this->spliceIntoPosition(1, '*/2');
    }

    public function everyThreeMinutes(): this {
        return $this->spliceIntoPosition(1, '*/3');
    }

    public function everyFourMinutes(): this {
        return $this->spliceIntoPosition(1, '*/4');
    }

    public function everyFiveMinutes(): this {
        return $this->spliceIntoPosition(1, '*/5');
    }

    public function everyTenMinutes(): this {
        return $this->spliceIntoPosition(1, '*/10');
    }

    public function everyFifteenMinutes(): this {
        return $this->spliceIntoPosition(1, '*/15');
    }

    public function everyThirtyMinutes(): this {
        return $this->spliceIntoPosition(1, '*/30');
    }

    public function hourly(): this {
        return $this->spliceIntoPosition(1, 0);
    }

    public function hourlyAt(CronFieldValue $offset): this {
        return $this->hourBasedSchedule($offset, '*');
    }

    public function everyOddHour(CronFieldValue $offset = 0): this {
        return $this->hourBasedSchedule($offset, '1-23/2');
    }

    public function everyTwoHours(CronFieldValue $offset = 0): this {
        return $this->hourBasedSchedule($offset, '*/2');
    }

    public function everyThreeHours(CronFieldValue $offset = 0): this {
        return $this->hourBasedSchedule($offset, '*/3');
    }

    public function everyFourHours(CronFieldValue $offset = 0): this {
        return $this->hourBasedSchedule($offset, '*/4');
    }

    public function everySixHours(CronFieldValue $offset = 0): this {
        return $this->hourBasedSchedule($offset, '*/6');
    }

    public function daily(): this {
        return $this->hourBasedSchedule(0, 0);
    }

    public function at(string $time): this {
        return $this->dailyAt($time);
    }

    // Seconds in the time are ignored.
    public function dailyAt(string $time): this {
        $segments = Str\split($time, ':');
        return $this->hourBasedSchedule(
            C\count($segments) >= 2 ? (int)$segments[1] : '0',
            (int)$segments[0],
        );
    }

    public function twiceDaily(int $first = 1, int $second = 13): this {
        return $this->twiceDailyAt($first, $second, 0);
    }

    public function twiceDailyAt(
        int $first = 1,
        int $second = 13,
        int $offset = 0,
    ): this {
        $hours = (string)$first.','.(string)$second;
        return $this->hourBasedSchedule($offset, $hours);
    }

    protected function hourBasedSchedule(
        CronFieldValue $minutes,
        CronFieldValue $hours,
    ): this {
        return $this->spliceIntoPosition(1, self::fieldText($minutes))
            ->spliceIntoPosition(2, self::fieldText($hours));
    }

    private static function fieldText(CronFieldValue $value): string {
        if ($value is vec<_>)
            return Str\join(Vec\map($value, $item ==> (string)$item), ',');
        return (string)$value;
    }

    public function weekdays(): this {
        return
            $this->days((string)Schedule::MONDAY.'-'.(string)Schedule::FRIDAY);
    }

    public function weekends(): this {
        return $this->days(
            (string)Schedule::SATURDAY.','.(string)Schedule::SUNDAY,
        );
    }

    public function mondays(): this {
        return $this->days(Schedule::MONDAY);
    }

    public function tuesdays(): this {
        return $this->days(Schedule::TUESDAY);
    }

    public function wednesdays(): this {
        return $this->days(Schedule::WEDNESDAY);
    }

    public function thursdays(): this {
        return $this->days(Schedule::THURSDAY);
    }

    public function fridays(): this {
        return $this->days(Schedule::FRIDAY);
    }

    public function saturdays(): this {
        return $this->days(Schedule::SATURDAY);
    }

    public function sundays(): this {
        return $this->days(Schedule::SUNDAY);
    }

    public function weekly(): this {
        return $this->spliceIntoPosition(1, 0)
            ->spliceIntoPosition(2, 0)
            ->spliceIntoPosition(5, 0);
    }

    public function weeklyOn(
        CronFieldValue $dayOfWeek,
        string $time = '0:0',
    ): this {
        $this->dailyAt($time);
        return $this->days($dayOfWeek);
    }

    public function monthly(): this {
        return $this->spliceIntoPosition(1, 0)
            ->spliceIntoPosition(2, 0)
            ->spliceIntoPosition(3, 1);
    }

    public function monthlyOn(
        CronFieldValue $dayOfMonth = 1,
        string $time = '0:0',
    ): this {
        $this->dailyAt($time);
        return $this->spliceIntoPosition(3, self::fieldText($dayOfMonth));
    }

    public function twiceMonthly(
        int $first = 1,
        int $second = 16,
        string $time = '0:0',
    ): this {
        $daysOfMonth = (string)$first.','.(string)$second;
        $this->dailyAt($time);
        return $this->spliceIntoPosition(3, $daysOfMonth);
    }

    public function lastDayOfMonth(string $time = '0:0'): this {
        $this->dailyAt($time);
        return $this->spliceIntoPosition(
            3,
            (int)$this->currentTime()->format('t'),
        );
    }

    public function daysOfMonth(DaysOfMonth $days, int ...$more): this {
        $list = $days is vec<_> ? $days : Vec\concat(vec[$days], $more);
        $this->dailyAt('0:0');
        return $this->spliceIntoPosition(
            3,
            Str\join(Vec\map($list, $day ==> (string)$day), ','),
        );
    }

    public function quarterly(): this {
        return $this->spliceIntoPosition(1, 0)
            ->spliceIntoPosition(2, 0)
            ->spliceIntoPosition(3, 1)
            ->spliceIntoPosition(4, '1-12/3');
    }

    public function quarterlyOn(
        CronFieldValue $dayOfQuarter = 1,
        string $time = '0:0',
    ): this {
        $this->dailyAt($time);
        return $this->spliceIntoPosition(3, self::fieldText($dayOfQuarter))
            ->spliceIntoPosition(4, '1-12/3');
    }

    public function yearly(): this {
        return $this->spliceIntoPosition(1, 0)
            ->spliceIntoPosition(2, 0)
            ->spliceIntoPosition(3, 1)
            ->spliceIntoPosition(4, 1);
    }

    public function yearlyOn(
        CronFieldValue $month = 1,
        CronFieldValue $dayOfMonth = 1,
        string $time = '0:0',
    ): this {
        $this->dailyAt($time);
        return $this->spliceIntoPosition(3, self::fieldText($dayOfMonth))
            ->spliceIntoPosition(4, self::fieldText($month));
    }

    public function days(CronFieldValue $days, arraykey ...$more): this {
        $list = $days is vec<_> ? $days : Vec\concat(vec[$days], $more);
        return $this->spliceIntoPosition(
            5,
            Str\join(Vec\map($list, $day ==> (string)$day), ','),
        );
    }

    public function timezone(string $timezone): this {
        $this->timezone = $timezone;
        return $this;
    }

    protected function spliceIntoPosition(
        int $position,
        arraykey $value,
    ): this {
        $segments = Regex\split($this->expression, re'/\s+/');
        $segments[$position - 1] = (string)$value;
        return $this->cron(Str\join($segments, ' '));
    }
}
