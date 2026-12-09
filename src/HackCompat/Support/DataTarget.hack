namespace HackCompat\Support;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Support\{Collection, Fluent};

/**
 * The target walking behind Laravel's data_get(), data_has(), data_set(),
 * data_fill() and data_forget() helpers (Illuminate/Collections/helpers):
 * vecs and dicts, Collections through all(), Fluent through its
 * ArrayAccess methods and, for "*", any KeyedTraversable.
 */
abstract final class DataTarget {
    public static function segments(\DataSetKey $key): vec<arraykey> {
        return $key is vec<_> ? $key : Str\split((string)$key, '.');
    }

    // The items "*" maps over and "{first}"/"{last}" pick from.
    public static function items(
        mixed $target,
    ): ?KeyedContainer<arraykey, mixed> {
        if ($target is vec<_> || $target is dict<_, _>) return $target;
        if ($target is Collection<_, _>) return $target->all();
        if ($target is Fluent) return $target->getAttributes();
        // Other Traversables are read by position.
        if ($target is Traversable<_>) return vec($target);
        return null;
    }

    // The key a container holds for the segment: a numeric string reads its
    // integer key, as PHP stores numeric string keys as integers.
    public static function key(
        KeyedContainer<arraykey, mixed> $items,
        arraykey $segment,
    ): ?arraykey {
        if (C\contains_key($items, $segment)) return $segment;
        if ($segment is string) {
            $index = (int)$segment;
            if ((string)$index === $segment && C\contains_key($items, $index))
                return $index;
        } else if (C\contains_key($items, (string)$segment)) {
            return (string)$segment;
        }
        return null;
    }

    // Whether the target holds the segment, and its value.
    public static function lookup(
        mixed $target,
        arraykey $segment,
    ): (bool, mixed) {
        if ($target is Fluent) {
            return $target->offsetExists($segment)
                ? tuple(true, $target->offsetGet($segment))
                : tuple(false, null);
        }
        $items = $target is Collection<_, _>
            ? $target->all()
            : ($target is vec<_> || $target is dict<_, _> ? $target : null);
        if ($items is null) return tuple(false, null);
        $key = self::key($items, $segment);
        return $key is null
            ? tuple(false, null)
            : tuple(true, \HH\idx($items, $key));
    }

    // The container with the key set; a vec that cannot hold the key becomes
    // a dict.
    public static function put(
        KeyedContainer<arraykey, mixed> $items,
        arraykey $key,
        mixed $value,
    ): KeyedContainer<arraykey, mixed> {
        if (
            $items is vec<_> &&
            $key is int &&
            $key >= 0 &&
            $key < C\count($items)
        ) {
            $items[$key] = $value;
            return $items;
        }
        $dict = dict($items);
        $dict[$key] = $value;
        return $dict;
    }

    public static function set(
        mixed $target,
        vec<arraykey> $segments,
        mixed $value,
        bool $overwrite,
    ): mixed {
        $segment = $segments[0];
        $rest = Vec\drop($segments, 1);
        if ($segment === '*') {
            if ($target is Fluent) {
                foreach ($target->getAttributes() as $key => $inner)
                    $target->offsetSet(
                        $key,
                        C\is_empty($rest)
                            ? ($overwrite ? $value : $inner)
                            : self::set($inner, $rest, $value, $overwrite),
                    );
                return $target;
            }
            $items =
                $target is vec<_> || $target is dict<_, _> ? $target : dict[];
            if (!C\is_empty($rest)) {
                foreach ($items as $key => $inner)
                    $items = self::put(
                        $items,
                        $key,
                        self::set($inner, $rest, $value, $overwrite),
                    );
            } else if ($overwrite) {
                foreach ($items as $key => $_)
                    $items = self::put($items, $key, $value);
            }
            return $items;
        }
        if ($target is Fluent) {
            $exists = $target->offsetExists($segment);
            if (!C\is_empty($rest))
                $target->offsetSet(
                    $segment,
                    self::set(
                        $exists ? $target->offsetGet($segment) : dict[],
                        $rest,
                        $value,
                        $overwrite,
                    ),
                );
            else if ($overwrite || !$exists)
                $target->offsetSet($segment, $value);
            return $target;
        }
        if ($target is vec<_> || $target is dict<_, _>) {
            $key = self::key($target, $segment);
            if (!C\is_empty($rest))
                return self::put(
                    $target,
                    $key ?? $segment,
                    self::set(
                        $key is null ? dict[] : \HH\idx($target, $key),
                        $rest,
                        $value,
                        $overwrite,
                    ),
                );
            if ($overwrite || $key is null)
                return self::put($target, $key ?? $segment, $value);
            return $target;
        }
        if (!C\is_empty($rest))
            return
                dict[$segment => self::set(dict[], $rest, $value, $overwrite)];
        return $overwrite ? dict[$segment => $value] : dict[];
    }

    public static function forget(
        mixed $target,
        vec<arraykey> $segments,
    ): mixed {
        $segment = $segments[0];
        $rest = Vec\drop($segments, 1);
        if ($target is Fluent) {
            if ($segment === '*') {
                if (!C\is_empty($rest))
                    foreach ($target->getAttributes() as $key => $inner)
                        $target->offsetSet($key, self::forget($inner, $rest));
            } else if (!C\is_empty($rest) && $target->offsetExists($segment)) {
                $target->offsetSet(
                    $segment,
                    self::forget($target->offsetGet($segment), $rest),
                );
            } else {
                $target->offsetUnset($segment);
            }
            return $target;
        }
        if (!($target is vec<_> || $target is dict<_, _>)) return $target;
        if ($segment === '*') {
            if (C\is_empty($rest)) return $target;
            $items = $target;
            foreach ($target as $key => $inner)
                $items = self::put($items, $key, self::forget($inner, $rest));
            return $items;
        }
        $key = self::key($target, $segment);
        if ($key is null) return $target;
        if (!C\is_empty($rest))
            return self::put(
                $target,
                $key,
                self::forget(\HH\idx($target, $key), $rest),
            );
        $dict = dict($target);
        unset($dict[$key]);
        return $dict;
    }
}
