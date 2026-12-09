use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Support\{Arr, Collection, Fluent};

// A data_get() key: a dot-notation path, its segments (a null segment
// stops the walk), or null for the target itself.
case type DataGetKey = null | arraykey | vec<?arraykey>;

// A data_set(), data_fill() or data_forget() key: a dot-notation path or
// its segments.
case type DataSetKey = arraykey | vec<arraykey>;

/**
 * Laravel's Collections helpers.php. PHP arrays are vecs and dicts; the
 * other targets the helpers walk are Collections (through all()), Fluent
 * (through its ArrayAccess methods, as Laravel's Arr::exists() uses
 * offsetExists()) and, for "*", any Traversable. Object properties are
 * not read: Hack objects have no dynamic properties. Laravel's value()
 * call on a Closure default is kept for data_get(). data_set(),
 * data_fill() and data_forget() take the target inout, as Laravel takes
 * it by reference, and return it; a vec that gains a key it cannot hold
 * becomes a dict, as a PHP list does.
 */

// Get an item from an array or object using "dot" notation.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function data_get(mixed $target, DataGetKey $key, mixed $default = null): mixed {
    if ($key is null) return $target;
    $segments = $key is vec<_> ? $key : Str\split((string)$key, '.');
    foreach ($segments as $i => $segment) {
        if ($segment is null) return $target;
        if ($segment === '*') {
            $items = \HackCompat\Support\DataTarget::items($target);
            if ($items is null) return Hacklar\DataPath::defaultValue($default);
            $rest = Vec\drop($segments, $i + 1);
            $result = vec[];
            foreach ($items as $item) {
                $result[] = data_get($item, $rest);
            }
            return
                C\contains($rest, '*') ? vec(Arr::collapse($result)) : $result;
        }
        if ($segment === '\\*') {
            $segment = '*';
        } else if ($segment === '\\{first}') {
            $segment = '{first}';
        } else if ($segment === '\\{last}') {
            $segment = '{last}';
        } else if ($segment === '{first}' || $segment === '{last}') {
            $items =
                \HackCompat\Support\DataTarget::items($target) ?? vec[$target];
            $found = $segment === '{first}'
                ? C\first_key($items)
                : C\last_key($items);
            if ($found is null) return Hacklar\DataPath::defaultValue($default);
            $segment = $found;
        }
        list($exists, $value) =
            \HackCompat\Support\DataTarget::lookup($target, $segment);
        if (!$exists) return Hacklar\DataPath::defaultValue($default);
        $target = $value;
    }
    return $target;
}

// Determine if a key / property exists on an array or object using "dot"
// notation.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function data_has(mixed $target, DataGetKey $key): bool {
    if ($key is null || $key === vec[] || $key === '') return false;
    $segments = $key is vec<_> ? $key : Str\split((string)$key, '.');
    foreach ($segments as $segment) {
        if ($segment is null) return false;
        list($exists, $value) =
            \HackCompat\Support\DataTarget::lookup($target, $segment);
        if (!$exists) return false;
        $target = $value;
    }
    return true;
}

// Set an item on an array or object using dot notation.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function data_set(
    inout mixed $target,
    DataSetKey $key,
    mixed $value,
    bool $overwrite = true,
): mixed {
    $target = \HackCompat\Support\DataTarget::set(
        $target,
        \HackCompat\Support\DataTarget::segments($key),
        $value,
        $overwrite,
    );
    return $target;
}

// Fill in data where it's missing.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function data_fill(inout mixed $target, DataSetKey $key, mixed $value): mixed {
    return data_set(inout $target, $key, $value, false);
}

// Remove / unset an item from an array or object using "dot" notation.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function data_forget(inout mixed $target, DataSetKey $key): mixed {
    $target = \HackCompat\Support\DataTarget::forget(
        $target,
        \HackCompat\Support\DataTarget::segments($key),
    );
    return $target;
}

// Get the first element of an array, or null when it is empty (Laravel's
// reset() returns false).
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function head<T>(Traversable<T> $array): ?T {
    return C\first($array);
}

// Get the last element from an array, or null when it is empty.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function last<T>(Traversable<T> $array): ?T {
    return C\last($array);
}

// Return the value if the condition is truthy, else the default.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function when<T>(mixed $condition, T $value, ?T $default = null): ?T {
    return \HackCompat\Support\truthy($condition) ? $value : $default;
}
