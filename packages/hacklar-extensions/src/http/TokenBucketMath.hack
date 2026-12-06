namespace Hacklar;

use namespace HH\Lib\{C, Math, Vec};
type TokenBucketSpec = shape(
    'maximum' => int,
    'period' => int,
    'capacity' => int,
);
type TokenBucketState = shape('credits' => vec<int>, 'updated_at' => int);
type TokenBucketDecision = shape(
    'maximum' => int,
    'remaining' => int,
    'retry_after' => int,
    'next' => ?\Hacklar\TokenBucketState,
);

abstract final class TokenBucketMath {
    const int MICROS_PER_SECOND = 1000000;
    // Lua represents numbers as binary64. Keep timestamps and credits exact.
    const int MAX_EXACT = 9007199254740991;

    public static function specs(
        vec<\Hacklar\RateQuota> $quotas,
    ): vec<\Hacklar\TokenBucketSpec> {
        $specs = dict[];
        foreach ($quotas as $quota) {
            $maximum = $quota['maximum'];
            $seconds = $quota['seconds'];
            invariant(
                $maximum > 0 &&
                    $seconds > 0 &&
                    $seconds <=
                        Math\int_div(self::MAX_EXACT, self::MICROS_PER_SECOND),
                'Invalid token bucket quota',
            );
            $period = $seconds * self::MICROS_PER_SECOND;
            invariant(
                $maximum <= Math\int_div(self::MAX_EXACT, $period),
                'Token bucket capacity is too large',
            );
            $specs[(string)$maximum.':'.(string)$period] = shape(
                'maximum' => $maximum,
                'period' => $period,
                'capacity' => $maximum * $period,
            );
            invariant(C\count($specs) <= 32, 'Too many token bucket quotas');
        }
        invariant(!C\is_empty($specs), 'Expected a token bucket quota');
        return Vec\sort(
            vec($specs),
            ($a, $b) ==> $a['maximum'] === $b['maximum']
                ? $a['period'] <=> $b['period']
                : $a['maximum'] <=> $b['maximum'],
        );
    }

    public static function full(
        vec<\Hacklar\TokenBucketSpec> $specs,
        int $now,
    ): \Hacklar\TokenBucketState {
        self::requireTimestamp($now);
        return shape(
            'credits' => Vec\map($specs, $spec ==> $spec['capacity']),
            'updated_at' => $now,
        );
    }

    public static function expires(
        vec<\Hacklar\TokenBucketSpec> $specs,
        int $updated,
    ): int {
        $period = 0;
        foreach ($specs as $spec)
            $period = Math\maxva($period, $spec['period']);
        return $updated + $period;
    }

    public static function assess(
        vec<\Hacklar\TokenBucketSpec> $specs,
        int $now,
        ?\Hacklar\TokenBucketState $state,
        bool $consume,
    ): \Hacklar\TokenBucketDecision {
        $state ??= self::full($specs, $now);
        $previous = $state['updated_at'];
        self::requireTimestamp($now);
        self::requireTimestamp($previous);
        invariant(
            !C\is_empty($specs) &&
                C\count($state['credits']) === C\count($specs),
            'Invalid token bucket state',
        );
        $updated = Math\maxva($now, $previous);
        $elapsed = $updated - $previous;
        $maximum = $specs[0]['maximum'];
        $remaining = $maximum;
        $wait = 0;
        $credits = vec[];
        foreach ($specs as $index => $spec) {
            $current = $state['credits'][$index];
            $capacity = $spec['capacity'];
            $rate = $spec['maximum'];
            $cost = $spec['period'];
            invariant(
                $current >= 0 && $current <= $capacity,
                'Invalid token bucket credit',
            );
            // Compare against the fill time before multiplying large intervals.
            $current = $elapsed >= self::ceilDiv($capacity - $current, $rate)
                ? $capacity
                : $current + $elapsed * $rate;
            $credits[] = $current;
            $tokens = Math\int_div($current, $cost);
            if ($tokens < $remaining) {
                $maximum = $rate;
                $remaining = $tokens;
            }
            if ($current < $cost)
                $wait =
                    Math\maxva($wait, self::ceilDiv($cost - $current, $rate));
        }
        $retry = $wait === 0
            ? 0
            : self::ceilDiv(($updated - $now) + $wait, self::MICROS_PER_SECOND);
        $next = null;
        if ($retry === 0 && $consume) {
            foreach ($specs as $index => $spec)
                $credits[$index] -= $spec['period'];
            $next = shape('credits' => $credits, 'updated_at' => $updated);
            $remaining--;
        }
        return shape(
            'maximum' => $maximum,
            'remaining' => $remaining,
            'retry_after' => $retry,
            'next' => $next,
        );
    }

    private static function ceilDiv(int $value, int $divisor): int {
        return $value === 0 ? 0 : 1 + Math\int_div($value - 1, $divisor);
    }

    private static function requireTimestamp(int $timestamp): void {
        invariant(
            $timestamp >= 0 && $timestamp <= self::MAX_EXACT,
            'Token bucket timestamps must be exact Unix microseconds',
        );
    }
}
