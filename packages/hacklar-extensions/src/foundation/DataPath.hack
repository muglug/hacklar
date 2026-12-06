namespace Hacklar;

use namespace HH\Lib\{C, Str, Vec};

abstract final class DataPath {
    public static function key(
        KeyedContainer<arraykey, mixed> $input,
        string $segment,
    ): arraykey {
        if (C\contains_key($input, $segment)) return $segment;
        $index = (int)$segment;
        return (string)$index === $segment ? $index : $segment;
    }

    public static function get(
        mixed $value,
        arraykey $path,
        mixed $default = null,
    ): mixed {
        if ($path is string)
            return self::bySegments($value, Str\split($path, '.'), $default);
        return ($value is dict<_, _> || $value is vec<_>) &&
            C\contains_key($value, $path)
            ? \HH\idx($value, $path)
            : self::defaultValue($default);
    }

    private static function bySegments(
        mixed $value,
        vec<string> $path,
        mixed $default = null,
    ): mixed {
        foreach ($path as $position => $segment) {
            if ($segment === '*') {
                if (!($value is vec<_> || $value is dict<_, _>))
                    return self::defaultValue($default);

                $remaining = Vec\drop($path, $position + 1);
                $collapse = C\contains($remaining, '*');
                $result = vec[];
                foreach ($value as $item) {
                    $matched = self::bySegments($item, $remaining);
                    if (!$collapse) {
                        $result[] = $matched;
                    } else if ($matched is vec<_>) {
                        foreach ($matched as $entry)
                            $result[] = $entry;
                    }
                }
                return $result;
            }

            if ($segment === '{first}' || $segment === '{last}') {
                if (!($value is vec<_> || $value is dict<_, _>))
                    throw new \InvalidArgumentException(
                        'Items cannot be represented by a scalar value.',
                    );
                if (C\is_empty($value)) return self::defaultValue($default);
                $value =
                    $segment === '{first}' ? C\first($value) : C\last($value);
                continue;
            }
            if (
                $segment === '\\*' ||
                $segment === '\\{first}' ||
                $segment === '\\{last}'
            )
                $segment = Str\slice($segment, 1);
            if (!($value is dict<_, _> || $value is vec<_>))
                return self::defaultValue($default);
            $key = self::key($value, $segment);
            if (!C\contains_key($value, $key))
                return self::defaultValue($default);
            $value = \HH\idx($value, $key);
        }
        return $value;
    }

    public static function defaultValue(mixed $default): mixed {
        if (!($default is \Closure)) return $default;
        /* HH_FIXME[4009] The closure signature is erased by the mixed default. */
        return $default();
    }

}
