namespace Hacklar;
abstract final class Value {
    public static function scalar(mixed $v)[]: \HackCompat\Scalar {
        if ($v is null || $v is arraykey || $v is float) return $v;
        throw new \InvalidArgumentException('Expected a scalar field');
    }

    public static function integer(mixed $v)[]: int {
        if ($v is int) return $v;
        invariant(
            $v is string && (string)(int)$v === $v,
            'Invalid integer returned by database',
        );
        return (int)$v;
    }

    public static function decimalFloat(mixed $v)[]: float {
        invariant(
            $v is num || ($v is string && \is_numeric($v)),
            'Invalid float returned by database',
        );
        return (float)$v;
    }

    public static function number(mixed $v)[]: num {
        if ($v is num) return $v;
        invariant(
            $v is string && \is_numeric($v),
            'Invalid number returned by database',
        );
        return (string)(int)$v === $v ? (int)$v : (float)$v;
    }
}
