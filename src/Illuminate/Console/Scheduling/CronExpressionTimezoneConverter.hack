namespace Illuminate\Console\Scheduling;

use namespace HH\Lib\{C, Dict, Math, Regex, Str, Vec};

/**
 * Laravel's conversion of a scheduled event's cron expression into the
 * timezone schedule:list displays. The event's timezone is a name here
 * (Laravel also accepts a DateTimeZone), the offset is taken at the
 * event's next run date from the clock Event uses, and fields that cannot
 * be shifted exactly leave the expression unchanged, as in Laravel.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's converter can be extended. */
class CronExpressionTimezoneConverter {
    // Convert an event cron expression to the display timezone. Returns one
    // or more expressions when values straddle a day boundary.
    public static function forEvent(
        Event $event,
        \DateTimeZone $timezone,
    ): vec<string> {
        $eventTimezone = static::resolveEventTimezone($event, $timezone);

        list($totalOffsetMinutes, $hourOffset, $minuteOffset) =
            static::offsetComponents($event, $eventTimezone, $timezone);

        if ($totalOffsetMinutes === 0) {
            return vec[$event->expression];
        }

        $segments = Regex\split(Str\trim($event->expression), re"/\s+/");

        if (C\count($segments) !== 5) {
            return vec[$event->expression];
        }

        return static::convert($segments, $hourOffset, $minuteOffset) ??
            vec[$event->expression];
    }

    // Resolve the timezone used by the given event.
    protected static function resolveEventTimezone(
        Event $event,
        \DateTimeZone $defaultTimezone,
    ): \DateTimeZone {
        return
            new \DateTimeZone($event->timezone ?? $defaultTimezone->getName());
    }

    // Get offset components between the event and display timezones.
    protected static function offsetComponents(
        Event $event,
        \DateTimeZone $eventTimezone,
        \DateTimeZone $displayTimezone,
    ): (int, int, int) {
        try {
            $at = $event->nextRunDate();
        } catch (\Throwable $_) {
            $at = new \DateTimeImmutable();
        }

        $totalOffsetMinutes = Math\int_div(
            $displayTimezone->getOffset($at) - $eventTimezone->getOffset($at),
            60,
        );

        return tuple(
            $totalOffsetMinutes,
            Math\int_div($totalOffsetMinutes, 60),
            $totalOffsetMinutes % 60,
        );
    }

    // Convert the expression segments by the given offsets.
    protected static function convert(
        vec<string> $segments,
        int $hourOffset,
        int $minuteOffset,
    ): ?vec<string> {
        $daysAreWildcard = $segments[2] === '*' &&
            $segments[3] === '*' &&
            $segments[4] === '*';

        $minuteGroups = static::shiftedGroups(
            $segments[0],
            $minuteOffset,
            0,
            59,
            $daysAreWildcard &&
                static::expand($segments[1], 0, 23) === Vec\range(0, 23),
        );

        if ($minuteGroups is null) {
            return null;
        }

        $expressions = vec[];

        foreach ($minuteGroups as $minuteCarry => $minuteValues) {
            $hourGroups = static::shiftedGroups(
                $segments[1],
                $hourOffset + $minuteCarry,
                0,
                23,
                $daysAreWildcard,
            );

            if ($hourGroups is null) {
                return null;
            }

            foreach ($hourGroups as $hourCarry => $hourValues) {
                $parts = $segments;
                $parts[0] = $minuteValues;
                $parts[1] = $hourValues;

                $carried = static::expressionsForHourCarry(
                    $segments,
                    $parts,
                    $hourCarry,
                );
                if ($carried is null) {
                    return null;
                }

                $expressions = Vec\concat($expressions, $carried);
            }
        }

        return $expressions;
    }

    // Build expressions for the given hour carry direction.
    protected static function expressionsForHourCarry(
        vec<string> $segments,
        vec<string> $parts,
        int $hourCarry,
    ): ?vec<string> {
        if ($hourCarry === 0) {
            return vec[Str\join($parts, ' ')];
        }

        if ($segments[4] !== '*') {
            // Cron treats restricted day-of-month and day-of-week fields as
            // an "or", so they cannot shift together...
            if ($segments[2] !== '*' || $segments[3] !== '*') {
                return null;
            }

            $days = static::expand($segments[4], 0, 7);
            if ($days is null) {
                return null;
            }

            $parts[4] = static::collapse(
                static::shiftWrapped($days, $hourCarry, 7),
                0,
                6,
            );

            return vec[Str\join($parts, ' ')];
        }

        if ($segments[2] === '*' && $segments[3] === '*') {
            return vec[Str\join($parts, ' ')];
        }

        $dayGroups =
            static::shiftDaysOfMonth($segments[2], $segments[3], $hourCarry);
        if ($dayGroups is null) {
            return null;
        }

        return Vec\map($dayGroups, $group ==> {
            $parts[2] = $group[0];
            $parts[3] = $group[1];

            return Str\join($parts, ' ');
        });
    }

    // Shift the day-of-month field by the given carry, respecting month
    // lengths.
    protected static function shiftDaysOfMonth(
        string $domField,
        string $monthField,
        int $carry,
    ): ?vec<(string, string)> {
        $months = $monthField === '*'
            ? Vec\range(1, 12)
            : static::expand($monthField, 1, 12);
        $days = $domField === '*'
            ? Vec\range(1, 31)
            : static::expand($domField, 1, 31);

        if ($months is null || $days is null) {
            return null;
        }

        $shifted = dict[];

        foreach ($months as $month) {
            foreach ($days as $day) {
                if ($month === 2 && $day === 29) {
                    return null;
                }

                if ($day > static::daysInMonth($month)) {
                    continue;
                }

                $targetMonth = $month;
                $targetDay = $day + $carry;

                while ($targetDay < 1) {
                    $targetMonth = $targetMonth === 1 ? 12 : $targetMonth - 1;

                    if ($targetMonth === 2) {
                        return null;
                    }

                    $targetDay += static::daysInMonth($targetMonth);
                }

                while ($targetDay > static::daysInMonth($targetMonth)) {
                    if ($targetMonth === 2) {
                        return null;
                    }

                    $targetDay -= static::daysInMonth($targetMonth);
                    $targetMonth = $targetMonth === 12 ? 1 : $targetMonth + 1;
                }

                $shifted[$targetMonth] ??= keyset[];
                $shifted[$targetMonth][] = $targetDay;
            }
        }

        if (C\is_empty($shifted)) {
            return null;
        }

        $groups = dict[];

        foreach ($shifted as $month => $monthDays) {
            $key = Str\join(Vec\sort(vec($monthDays)), ',');
            $groups[$key] ??= vec[];
            $groups[$key][] = $month;
        }

        return Vec\map_with_key(
            $groups,
            ($dayList, $groupMonths) ==> tuple(
                static::collapse(
                    Vec\map(Str\split($dayList, ','), $day ==> (int)$day),
                    1,
                    31,
                ),
                static::collapse(Vec\sort($groupMonths), 1, 12),
            ),
        );
    }

    // Get the number of days in the given month of a non-leap year.
    protected static function daysInMonth(int $month): int {
        return vec[31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][$month - 1];
    }

    // Shift a cron field by the given offset and group it by carry
    // direction.
    protected static function shiftedGroups(
        string $field,
        int $offset,
        int $min,
        int $max,
        bool $mergeCarries,
    ): ?dict<int, string> {
        if ($offset === 0) {
            return dict[0 => $field];
        }

        $values = static::expand($field, $min, $max);
        if ($values is null) {
            return null;
        }

        $groups = static::shiftAndGroupValues(
            $values,
            $offset,
            $max - $min + 1,
            $min,
        );

        if ($mergeCarries && C\count($groups) > 1) {
            $groups = dict[0 => static::mergeGroups($groups)];
        }

        return
            Dict\map($groups, $group ==> static::collapse($group, $min, $max));
    }

    // Expand a cron field into the sorted list of values it matches.
    protected static function expand(
        string $field,
        int $min,
        int $max,
    ): ?vec<int> {
        if ($field === '*') {
            return Vec\range($min, $max);
        }

        $values = vec[];

        foreach (Str\split($field, ',') as $part) {
            $matches =
                Regex\first_match($part, re"/^(\*|\d+(?:-\d+)?)(?:\/(\d+))?$/");
            if ($matches is null) {
                return null;
            }

            $stepText = $matches[2];
            $step = $stepText !== '' ? (int)$stepText : null;

            if ($step === 0) {
                return null;
            }

            if ($matches[1] === '*') {
                $start = $min;
                $end = $max;
            } else if (Str\contains($matches[1], '-')) {
                $bounds = Str\split($matches[1], '-');
                $start = (int)$bounds[0];
                $end = (int)$bounds[1];
            } else {
                $start = (int)$matches[1];
                $end = $step is null ? (int)$matches[1] : $max;
            }

            if ($start < $min || $end > $max || $start > $end) {
                return null;
            }

            for ($value = $start; $value <= $end; $value += $step ?? 1) {
                $values[] = $value;
            }
        }

        return Vec\sort(Vec\unique($values));
    }

    // Shift values in a cron field and group them by carry direction.
    protected static function shiftAndGroupValues(
        vec<int> $values,
        int $offset,
        int $mod,
        int $min = 0,
    ): dict<int, vec<int>> {
        $groups = dict[];

        foreach ($values as $value) {
            $carry = (int)Math\floor(($value + $offset - $min) / $mod);

            $groups[$carry] ??= vec[];
            $groups[$carry][] = $value + $offset - $carry * $mod;
        }

        return Dict\map($groups, $group ==> Vec\sort($group));
    }

    // Shift values within a cron field, wrapping around its domain.
    protected static function shiftWrapped(
        vec<int> $values,
        int $offset,
        int $mod,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $min = 0,
    ): vec<int> {
        return Vec\sort(Vec\unique(Vec\map(
            $values,
            $value ==> (($value + $offset - $min) % $mod + $mod) % $mod + $min,
        )));
    }

    // Merge grouped values into a single sorted group.
    protected static function mergeGroups(
        dict<int, vec<int>> $groups,
    ): vec<int> {
        return Vec\sort(Vec\flatten($groups));
    }

    // Collapse a sorted list of values into the most compact cron field
    // syntax.
    protected static function collapse(
        vec<int> $values,
        int $min,
        int $max,
    ): string {
        if ($values === Vec\range($min, $max)) {
            return '*';
        }

        if (C\count($values) === 1) {
            return (string)$values[0];
        }

        $steps = Vec\unique(Vec\map(
            Vec\range(1, C\count($values) - 1),
            $index ==> $values[$index] - $values[$index - 1],
        ));

        if (C\count($values) < 3 || C\count($steps) > 1) {
            return static::collapseRuns($values);
        }

        $first = $values[0];
        $last = C\lastx($values);
        $step = $steps[0];

        if ($step === 1) {
            return $first.'-'.$last;
        }

        return $first === $min && $last + $step > $max
            ? '*/'.$step
            : $first.'-'.$last.'/'.$step;
    }

    // Collapse consecutive runs of three or more values into ranges.
    protected static function collapseRuns(vec<int> $values): string {
        $runs = vec[];
        $run = vec[];
        foreach ($values as $value) {
            if (!C\is_empty($run) && $value !== C\lastx($run) + 1) {
                $runs[] = $run;
                $run = vec[];
            }
            $run[] = $value;
        }
        if (!C\is_empty($run)) $runs[] = $run;

        return Str\join(
            Vec\map(
                $runs,
                $one ==> C\count($one) >= 3
                    ? $one[0].'-'.C\lastx($one)
                    : Str\join(Vec\map($one, $value ==> (string)$value), ','),
            ),
            ',',
        );
    }
}
