namespace Illuminate\Support;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Contracts\Support\{Arrayable, Jsonable};

// Laravel's string|int|array key-or-keys arguments: one key, a list of
// keys, or null for none.
case type KeyOrKeys = null | arraykey | vec<arraykey>;

// pluck()'s value and key arguments: a dot-notation path, its segments, a
// callback given each item, or null for the item itself.
case type PluckPath = null
    | arraykey
    | vec<arraykey>
    | (function(mixed): mixed);

// keyBy()'s argument: a dot-notation path, its segments, or a callback
// given each item and its key.
case type KeyByPath = arraykey
    | vec<arraykey>
    | (function(mixed, arraykey): arraykey);

// One of sort()'s comparisons: a dot-notation path sorted ascending, a
// (path, ascending) pair, or a comparison callback.
case type SortComparison = string
    | (string, bool)
    | (function(mixed, mixed): int);

// sort()'s argument: null to sort by value, a dot-notation path, a callback
// giving each item's sort value, or a list of comparisons.
case type SortBy = null
    | string
    | (function(mixed, arraykey): mixed)
    | vec<SortComparison>;

// toCssClasses() and toCssStyles()'s argument.
case type CssList = string | KeyedContainer<arraykey, mixed>;

/**
 * Laravel's Illuminate\Support\Arr. PHP arrays are Hack containers: inputs
 * are KeyedContainers (vec or dict), and results that keep keys are dicts,
 * with numeric string keys as integers, as PHP stores them. Lists Laravel
 * always builds as lists (flatten, crossJoin, divide, shuffle) are vecs.
 * Methods Laravel takes the array by reference for (set, forget, pull,
 * push) take it inout as a dict. Dot-notation lookups descend through
 * containers and Collections; ArrayAccess objects and object properties
 * are not read. Laravel's value() call on defaults (a Closure default
 * being called) is left out, as are Macroable and casting arbitrary
 * objects to arrays in from(). Comparisons follow PHP 8's rules, not
 * HHVM's.
 */
final class Arr {
    // Determine whether the given value is array accessible.
    public static function accessible(mixed $value): bool {
        return self::container($value) is nonnull;
    }

    // Determine whether the given value is arrayable.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function arrayable(mixed $value): bool {
        return $value is Traversable<_> ||
            $value is Arrayable<_, _> ||
            $value is Jsonable ||
            $value is \JsonSerializable;
    }

    // Add an element to an array using "dot" notation if it doesn't exist.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function add(
        KeyedContainer<arraykey, mixed> $array,
        arraykey $key,
        mixed $value,
    ): dict<arraykey, mixed> {
        $array = dict($array);
        if (self::get($array, $key) is null) {
            /* HAKANA_IGNORE[UnusedReturnValue] set() updates $array. */
            self::set(inout $array, $key, $value);
        }
        return $array;
    }

    // Get an array item from an array using "dot" notation.
    public static function array(
        mixed $array,
        ?arraykey $key,
        ?KeyedContainer<arraykey, mixed> $default = null,
    ): KeyedContainer<arraykey, mixed> {
        $value = self::get($array, $key, $default);
        if ($value is vec<_>) return $value;
        if ($value is dict<_, _>) return dict($value);
        throw self::typeError($key, 'an array', $value);
    }

    // Get a boolean item from an array using "dot" notation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function boolean(
        mixed $array,
        ?arraykey $key,
        ?bool $default = null,
    ): bool {
        $value = self::get($array, $key, $default);
        if ($value is bool) return $value;
        throw self::typeError($key, 'a boolean', $value);
    }

    // Collapse an array of arrays into a single array, as array_merge
    // does: integer keys are renumbered and string keys kept.
    public static function collapse(
        Traversable<mixed> $array,
    ): dict<arraykey, mixed> {
        $results = dict[];
        $next = 0;
        foreach ($array as $values) {
            $values = $values is \Illuminate\Support\Collection<_, _> ||
                $values is LazyCollection<_, _>
                ? $values->all()
                : $values;
            if (!($values is KeyedContainer<_, _>)) continue;
            foreach ($values as $key => $value) {
                if ($key is int) {
                    $results[$next] = $value;
                    $next++;
                } else {
                    $results[$key] = $value;
                }
            }
        }
        return $results;
    }

    // Cross join the given arrays, returning all possible permutations.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function crossJoin<T>(Traversable<T> ...$arrays): vec<vec<T>> {
        $results = vec[vec[]];
        foreach ($arrays as $array) {
            $append = vec[];
            foreach ($results as $product) {
                foreach ($array as $item) {
                    $row = $product;
                    $row[] = $item;
                    $append[] = $row;
                }
            }
            $results = $append;
        }
        return $results;
    }

    // Divide an array into two arrays. One with keys and the other with
    // values.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function divide<Tk as arraykey, Tv>(
        KeyedContainer<Tk, Tv> $array,
    ): (vec<Tk>, vec<Tv>) {
        return tuple(Vec\keys($array), vec($array));
    }

    // Flatten a multi-dimensional associative array with dots.
    public static function dot(
        KeyedTraversable<arraykey, mixed> $array,
        string $prepend = '',
        num $depth = \INF,
    ): dict<arraykey, mixed> {
        $results = dict[];
        self::flattenDots($array, $prepend, 0, $depth, inout $results);
        return $results;
    }

    // Convert a flatten "dot" notation array into an expanded array.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function undot(
        KeyedTraversable<arraykey, mixed> $array,
    ): dict<arraykey, mixed> {
        $results = dict[];
        foreach ($array as $key => $value) {
            /* HAKANA_IGNORE[UnusedReturnValue] set() updates $results. */
            self::set(inout $results, $key, $value);
        }
        return $results;
    }

    // Get all of the given array except for a specified array of keys.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function except(
        KeyedContainer<arraykey, mixed> $array,
        KeyOrKeys $keys,
    ): dict<arraykey, mixed> {
        $array = dict($array);
        self::forget(inout $array, $keys);
        return $array;
    }

    // Get all of the given array except for a specified array of values.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function exceptValues<Tk as arraykey, Tv>(
        KeyedContainer<Tk, Tv> $array,
        mixed $values,
        bool $strict = false,
    ): dict<Tk, Tv> {
        $values = self::castToList($values);
        return Dict\filter(
            $array,
            $value ==> !self::inValues($value, $values, $strict),
        );
    }

    // Determine if the given key exists in the provided array.
    public static function exists(mixed $array, ?arraykey $key): bool {
        $items = self::container($array);
        return
            $items is nonnull && self::heldKey($items, $key ?? '') is nonnull;
    }

    // Return the first element in an iterable passing a given truth test.
    public static function first<Tk, Tv>(
        KeyedTraversable<Tk, Tv> $array,
        ?(function(Tv, Tk): bool) $callback = null,
        ?Tv $default = null,
    ): ?Tv {
        foreach ($array as $key => $value) {
            if ($callback is null || $callback($value, $key)) return $value;
        }
        return $default;
    }

    // Return the last element in an array passing a given truth test.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function last<Tk, Tv>(
        KeyedTraversable<Tk, Tv> $array,
        ?(function(Tv, Tk): bool) $callback = null,
        ?Tv $default = null,
    ): ?Tv {
        $found = false;
        $last = null;
        foreach ($array as $key => $value) {
            if ($callback is null || $callback($value, $key)) {
                $found = true;
                $last = $value;
            }
        }
        return $found ? $last : $default;
    }

    // Take the first or last {$limit} items from an array. Integer keys are
    // renumbered, as array_slice does.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function take<Tk as arraykey, Tv>(
        KeyedContainer<Tk, Tv> $array,
        int $limit,
    ): dict<arraykey, Tv> {
        $count = C\count($array);
        if ($limit < 0) {
            $offset = $count + $limit < 0 ? 0 : $count + $limit;
            $length = -$limit;
        } else {
            $offset = 0;
            $length = $limit;
        }
        $results = dict[];
        $next = 0;
        $index = 0;
        foreach ($array as $key => $value) {
            if ($index >= $offset && $index < $offset + $length) {
                if ($key is int) {
                    $results[$next] = $value;
                    $next++;
                } else {
                    $results[$key] = $value;
                }
            }
            $index++;
        }
        return $results;
    }

    // Flatten a multi-dimensional array into a single level.
    public static function flatten(
        Traversable<mixed> $array,
        num $depth = \INF,
    ): vec<mixed> {
        $result = vec[];
        foreach ($array as $item) {
            $item = $item is \Illuminate\Support\Collection<_, _> ||
                $item is LazyCollection<_, _>
                ? $item->all()
                : $item;
            if (!($item is KeyedContainer<_, _>)) {
                $result[] = $item;
                continue;
            }
            $values =
                $depth === 1 ? vec($item) : self::flatten($item, $depth - 1);
            foreach ($values as $value) {
                $result[] = $value;
            }
        }
        return $result;
    }

    // Get a float item from an array using "dot" notation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function float(
        mixed $array,
        ?arraykey $key,
        ?float $default = null,
    ): float {
        $value = self::get($array, $key, $default);
        if ($value is float) return $value;
        throw self::typeError($key, 'a float', $value);
    }

    // Remove one or many array items from a given array using "dot"
    // notation.
    public static function forget(
        inout dict<arraykey, mixed> $array,
        KeyOrKeys $keys,
    ): void {
        foreach (self::keyList($keys) as $key) {
            // If the exact key exists in the top-level, remove it.
            if (self::exists($array, $key)) {
                unset($array[self::normalizeKey($key)]);
                continue;
            }
            $forgotten = self::forgetPath($array, self::segments($key));
            if ($forgotten is nonnull) $array = $forgotten;
        }
    }

    // Get the underlying array of items from the given argument.
    public static function from(mixed $items): dict<arraykey, mixed> {
        if ($items is KeyedContainer<_, _>) return dict($items);
        if ($items is \Illuminate\Support\Collection<_, _>)
            return dict($items->all());
        if ($items is Arrayable<_, _>) return dict($items->toArray());
        if ($items is KeyedTraversable<_, _>) {
            $result = dict[];
            foreach ($items as $key => $value) {
                $result[self::arrayKey($key)] = $value;
            }
            return $result;
        }
        if ($items is Traversable<_>) return dict(vec($items));
        if ($items is Jsonable) {
            $decoded = \json_decode($items->toJson(), true);
            return dict($decoded as KeyedContainer<_, _>);
        }
        if ($items is \JsonSerializable) {
            return dict(self::castToList($items->jsonSerialize(), true));
        }
        throw new \InvalidArgumentException(
            'Items cannot be represented by a scalar value.',
        );
    }

    // Get an item from an array using "dot" notation.
    public static function get(
        mixed $array,
        ?arraykey $key,
        mixed $default = null,
    ): mixed {
        $items = self::container($array);
        if ($items is null) return $default;
        if ($key is null) return $array;
        $direct = self::heldKey($items, $key);
        if ($direct is nonnull) return $items[$direct];
        if (!($key is string) || !Str\contains($key, '.')) return $default;
        $value = $array;
        foreach (self::segments($key) as $segment) {
            $items = self::container($value);
            $held = $items is null ? null : self::heldKey($items, $segment);
            if ($items is null || $held is null) return $default;
            $value = $items[$held];
        }
        return $value;
    }

    // Check if an item or items exist in an array using "dot" notation.
    public static function has(mixed $array, KeyOrKeys $keys): bool {
        $keys = self::keyList($keys);
        $items = self::container($array);
        if ($items is null || C\is_empty($items) || C\is_empty($keys))
            return false;
        foreach ($keys as $key) {
            if (self::exists($items, $key)) continue;
            $value = $items;
            foreach (self::segments($key) as $segment) {
                $level = self::container($value);
                $held = $level is null ? null : self::heldKey($level, $segment);
                if ($level is null || $held is null) return false;
                $value = $level[$held];
            }
        }
        return true;
    }

    // Determine if all keys exist in an array using "dot" notation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function hasAll(mixed $array, KeyOrKeys $keys): bool {
        $keys = self::keyList($keys);
        $items = self::container($array);
        if ($items is null || C\is_empty($items) || C\is_empty($keys))
            return false;
        return C\every($keys, $key ==> self::has($items, $key));
    }

    // Determine if any of the keys exist in an array using "dot" notation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function hasAny(mixed $array, KeyOrKeys $keys): bool {
        $keys = self::keyList($keys);
        $items = self::container($array);
        if ($items is null || C\is_empty($items) || C\is_empty($keys))
            return false;
        return C\any($keys, $key ==> self::has($items, $key));
    }

    // Determine if all items pass the given truth test.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function every<Tk, Tv>(
        KeyedTraversable<Tk, Tv> $array,
        (function(Tv, Tk): bool) $callback,
    ): bool {
        foreach ($array as $key => $value) {
            if (!$callback($value, $key)) return false;
        }
        return true;
    }

    // Determine if some items pass the given truth test.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function some<Tk, Tv>(
        KeyedTraversable<Tk, Tv> $array,
        (function(Tv, Tk): bool) $callback,
    ): bool {
        foreach ($array as $key => $value) {
            if ($callback($value, $key)) return true;
        }
        return false;
    }

    // Get an integer item from an array using "dot" notation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function integer(
        mixed $array,
        ?arraykey $key,
        ?int $default = null,
    ): int {
        $value = self::get($array, $key, $default);
        if ($value is int) return $value;
        throw self::typeError($key, 'an integer', $value);
    }

    // Determines if an array is associative: its keys are not sequential
    // integers beginning with zero.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function isAssoc(KeyedContainer<arraykey, mixed> $array): bool {
        return !self::isList($array);
    }

    // Determines if an array is a list: its keys are sequential integers
    // beginning with zero.
    public static function isList(
        KeyedContainer<arraykey, mixed> $array,
    ): bool {
        if ($array is vec<_>) return true;
        $index = 0;
        foreach ($array as $key => $_) {
            if ($key !== $index) return false;
            $index++;
        }
        return true;
    }

    // Join all items using a string. The final items can use a separate
    // glue string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function join(
        KeyedContainer<arraykey, mixed> $array,
        string $glue,
        string $finalGlue = '',
    ): string {
        $values = Vec\map($array, $value ==> self::stringOf($value));
        if ($finalGlue === '') return Str\join($values, $glue);
        $count = C\count($values);
        if ($count === 0) return '';
        if ($count === 1) return $values[0];
        return Str\join(Vec\take($values, $count - 1), $glue).
            $finalGlue.
            $values[$count - 1];
    }

    // Key an associative array by a field or using a callback.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function keyBy<Tk as arraykey, Tv>(
        KeyedContainer<Tk, Tv> $array,
        KeyByPath $keyBy,
    ): dict<arraykey, Tv> {
        $results = dict[];
        foreach ($array as $key => $value) {
            if ($keyBy is arraykey) {
                $resolved = self::dataGet($value, self::segments($keyBy));
            } else if ($keyBy is vec<_>) {
                $resolved = self::dataGet($value, $keyBy);
            } else {
                $resolved = $keyBy($value, $key);
            }
            $results[self::arrayKey($resolved)] = $value;
        }
        return $results;
    }

    // Prepend the key names of an associative array.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function prependKeysWith<Tk as arraykey, Tv>(
        KeyedContainer<Tk, Tv> $array,
        string $prependWith,
    ): dict<arraykey, Tv> {
        $results = dict[];
        foreach ($array as $key => $value) {
            $results[self::normalizeKey($prependWith.(string)$key)] = $value;
        }
        return $results;
    }

    // Get a subset of the items from the given array.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function only<Tk as arraykey, Tv>(
        KeyedContainer<Tk, Tv> $array,
        KeyOrKeys $keys,
    ): dict<Tk, Tv> {
        $wanted =
            Vec\map(self::keyList($keys), $key ==> self::normalizeKey($key));
        return Dict\filter_with_key(
            $array,
            ($key, $_) ==> C\contains($wanted, $key),
        );
    }

    // Get a subset of the items from the given array by value.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function onlyValues<Tk as arraykey, Tv>(
        KeyedContainer<Tk, Tv> $array,
        mixed $values,
        bool $strict = false,
    ): dict<Tk, Tv> {
        $values = self::castToList($values);
        return Dict\filter(
            $array,
            $value ==> self::inValues($value, $values, $strict),
        );
    }

    // Select an array of values from an array.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function select<Tk as arraykey>(
        KeyedContainer<Tk, mixed> $array,
        KeyOrKeys $keys,
    ): dict<Tk, dict<arraykey, mixed>> {
        $keys = self::keyList($keys);
        return Dict\map($array, $item ==> {
            $result = dict[];
            $items = self::container($item);
            if ($items is null) return $result;
            foreach ($keys as $key) {
                $key = self::normalizeKey($key);
                if (C\contains_key($items, $key)) $result[$key] = $items[$key];
            }
            return $result;
        });
    }

    // Pluck an array of values from an array.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function pluck(
        Traversable<mixed> $array,
        PluckPath $value,
        PluckPath $key = null,
    ): dict<arraykey, mixed> {
        $results = dict[];
        $next = 0;
        foreach ($array as $item) {
            $itemValue = self::pluckValue($item, $value);
            // If the key is "null", we will just append the value to the
            // array and keep looping. Otherwise we will key the array using
            // the value of the key we received from the developer.
            if ($key is null) {
                $results[$next] = $itemValue;
                $next++;
            } else {
                $itemKey = self::arrayKey(self::pluckValue($item, $key));
                $results[$itemKey] = $itemValue;
                if ($itemKey is int && $itemKey >= $next) $next = $itemKey + 1;
            }
        }
        return $results;
    }

    // Run a map over each of the items in the array.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function map<Tk as arraykey, Tv, T>(
        KeyedContainer<Tk, Tv> $array,
        (function(Tv, Tk): T) $callback,
    ): dict<Tk, T> {
        return Dict\map_with_key(
            $array,
            ($key, $value) ==> $callback($value, $key),
        );
    }

    // Run an associative map over each of the items. The callback should
    // return an associative array with a single key/value pair.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function mapWithKeys<Tk as arraykey, Tv, Tk2 as arraykey, T>(
        KeyedContainer<Tk, Tv> $array,
        (function(Tv, Tk): KeyedContainer<Tk2, T>) $callback,
    ): dict<Tk2, T> {
        $result = dict[];
        foreach ($array as $key => $value) {
            foreach ($callback($value, $key) as $mapKey => $mapValue) {
                $result[$mapKey] = $mapValue;
            }
        }
        return $result;
    }

    // Run a map over each nested chunk of items; the callback is given the
    // chunk's items and then its key.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function mapSpread<Tk as arraykey, T>(
        KeyedContainer<Tk, KeyedContainer<arraykey, mixed>> $array,
        (function(mixed...): T) $callback,
    ): dict<Tk, T> {
        return Dict\map_with_key(
            $array,
            ($key, $chunk) ==> {
                $arguments = vec<mixed>($chunk);
                $arguments[] = $key;
                return $callback(...$arguments);
            },
        );
    }

    // Push an item onto the beginning of an array. Without a key, integer
    // keys are renumbered, as array_unshift does.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function prepend(
        KeyedContainer<arraykey, mixed> $array,
        mixed $value,
        ?arraykey $key = null,
    ): dict<arraykey, mixed> {
        if ($key is nonnull) {
            $result = dict[self::normalizeKey($key) => $value];
            foreach ($array as $k => $v) {
                if (!C\contains_key($result, $k)) $result[$k] = $v;
            }
            return $result;
        }
        $result = dict[0 => $value];
        $next = 1;
        foreach ($array as $k => $v) {
            if ($k is int) {
                $result[$next] = $v;
                $next++;
            } else {
                $result[$k] = $v;
            }
        }
        return $result;
    }

    // Get a value from the array, and remove it.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function pull(
        inout dict<arraykey, mixed> $array,
        arraykey $key,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        mixed $default = null,
    ): mixed {
        $value = self::get($array, $key, $default);
        self::forget(inout $array, $key);
        return $value;
    }

    // Convert the array into a query string.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function query(KeyedContainer<arraykey, mixed> $array): string {
        return \http_build_query($array, '', '&', \PHP_QUERY_RFC3986);
    }

    // Get one or a specified number of random values from an array: one
    // value when $number is null, otherwise a vec of values, or a dict when
    // keys are preserved.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function random<Tk as arraykey, Tv>(
        KeyedContainer<Tk, Tv> $array,
        ?int $number = null,
        bool $preserveKeys = false,
    ): mixed {
        $requested = $number ?? 1;
        $count = C\count($array);
        if ($requested > $count) {
            throw new \InvalidArgumentException(
                'You requested '.
                (string)$requested.
                ' items, but there are only '.
                (string)$count.
                ' items available.',
            );
        }
        if ($count === 0 || ($number is nonnull && $number <= 0)) {
            if ($number is null) return null;
            return $preserveKeys ? dict[] : vec[];
        }
        $keys = Vec\keys($array);
        // Like Randomizer::pickArrayKeys, the picked keys keep their order.
        $picked = Vec\sort(
            Vec\take(Vec\shuffle(Vec\range(0, $count - 1)), $requested),
        );
        if ($number is null) return $array[$keys[$picked[0]]];
        if ($preserveKeys) {
            $results = dict[];
            foreach ($picked as $index) {
                $results[$keys[$index]] = $array[$keys[$index]];
            }
            return $results;
        }
        return Vec\map($picked, $index ==> $array[$keys[$index]]);
    }

    // Set an array item to a given value using "dot" notation, returning
    // the innermost array set. If no key is given to the method, the entire
    // array will be replaced.
    public static function set(
        inout dict<arraykey, mixed> $array,
        ?arraykey $key,
        mixed $value,
    ): dict<arraykey, mixed> {
        if ($key is null) {
            $array = dict($value as KeyedContainer<_, _>);
            return $array;
        }
        $innermost = dict[];
        $array = self::setPath(
            $array,
            self::segments($key),
            $value,
            inout $innermost,
        );
        return $innermost;
    }

    // Push an item into an array using "dot" notation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public static function push(
        inout dict<arraykey, mixed> $array,
        ?arraykey $key,
        mixed ...$values
    ): dict<arraykey, mixed> {
        $target = self::array($array, $key, vec[]);
        if ($target is vec<_>) {
            $list = vec<mixed>($target);
            foreach ($values as $value) {
                $list[] = $value;
            }
            return self::set(inout $array, $key, $list);
        }
        $map = dict($target);
        $next = 0;
        foreach ($map as $k => $_) {
            if ($k is int && $k >= $next) $next = $k + 1;
        }
        foreach ($values as $value) {
            $map[$next] = $value;
            $next++;
        }
        return self::set(inout $array, $key, $map);
    }

    // Shuffle the given array and return the result.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function shuffle<Tv>(Traversable<Tv> $array): vec<Tv> {
        return Vec\shuffle($array);
    }

    // Get the first item in the array, but only if exactly one item exists.
    // Otherwise, throw an exception.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function sole<Tk as arraykey, Tv>(
        KeyedContainer<Tk, Tv> $array,
        ?(function(Tv, Tk): bool) $callback = null,
    ): Tv {
        $items = $callback is null ? $array : self::where($array, $callback);
        $count = C\count($items);
        if ($count === 0) throw new ItemNotFoundException();
        if ($count > 1) throw new MultipleItemsFoundException($count);
        return C\firstx($items);
    }

    // Sort the array using the given callback or "dot" notation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function sort<Tk as arraykey, Tv>(
        KeyedContainer<Tk, Tv> $array,
        SortBy $callback = null,
    ): dict<Tk, Tv> {
        return self::sortBy($array, $callback, false);
    }

    // Sort the array in descending order using the given callback or "dot"
    // notation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function sortDesc<Tk as arraykey, Tv>(
        KeyedContainer<Tk, Tv> $array,
        SortBy $callback = null,
    ): dict<Tk, Tv> {
        if ($callback is vec<_>) {
            $callback = Vec\map(
                $callback,
                ($comparison): SortComparison ==> {
                    if ($comparison is string) return tuple($comparison, false);
                    if ($comparison is (string, bool))
                        return tuple($comparison[0], false);
                    return $comparison;
                },
            );
        }
        return self::sortBy($array, $callback, true);
    }

    // Recursively sort an array by keys and values. Lists are sorted by
    // value and renumbered; other arrays are sorted by key. Nested vecs
    // stay vecs.
    public static function sortRecursive(
        KeyedContainer<arraykey, mixed> $array,
        int $options = \SORT_REGULAR,
        bool $descending = false,
    ): dict<arraykey, mixed> {
        return
            dict(self::sortRecursiveContainer($array, $options, $descending));
    }

    // Recursively sort an array by keys and values in descending order.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function sortRecursiveDesc(
        KeyedContainer<arraykey, mixed> $array,
        int $options = \SORT_REGULAR,
    ): dict<arraykey, mixed> {
        return self::sortRecursive($array, $options, true);
    }

    // Get a string item from an array using "dot" notation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function string(
        mixed $array,
        ?arraykey $key,
        ?string $default = null,
    ): string {
        $value = self::get($array, $key, $default);
        if ($value is string) return $value;
        throw self::typeError($key, 'a string', $value);
    }

    // Conditionally compile classes from an array into a CSS class list.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function toCssClasses(CssList $array): string {
        $classes = vec[];
        foreach (self::wrap($array) as $class => $constraint) {
            if ($class is int) {
                $classes[] = self::stringOf($constraint);
            } else if (self::truthy($constraint)) {
                $classes[] = $class;
            }
        }
        return Str\join($classes, ' ');
    }

    // Conditionally compile styles from an array into a style list.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function toCssStyles(CssList $array): string {
        $styles = vec[];
        foreach (self::wrap($array) as $class => $constraint) {
            if ($class is int) {
                $styles[] = \Illuminate\Support\Str::finish(
                    self::stringOf($constraint),
                    ';',
                );
            } else if (self::truthy($constraint)) {
                $styles[] = \Illuminate\Support\Str::finish($class, ';');
            }
        }
        return Str\join($styles, ' ');
    }

    // Filter the array using the given callback.
    public static function where<Tk as arraykey, Tv>(
        KeyedContainer<Tk, Tv> $array,
        (function(Tv, Tk): bool) $callback,
    ): dict<Tk, Tv> {
        return Dict\filter_with_key(
            $array,
            ($key, $value) ==> $callback($value, $key),
        );
    }

    // Filter the array using the negation of the given callback.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function reject<Tk as arraykey, Tv>(
        KeyedContainer<Tk, Tv> $array,
        (function(Tv, Tk): bool) $callback,
    ): dict<Tk, Tv> {
        return self::where($array, ($value, $key) ==> !$callback($value, $key));
    }

    // Partition the array into two arrays using the given callback.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function partition<Tk as arraykey, Tv>(
        KeyedTraversable<Tk, Tv> $array,
        (function(Tv, Tk): bool) $callback,
    ): (dict<Tk, Tv>, dict<Tk, Tv>) {
        $passed = dict[];
        $failed = dict[];
        foreach ($array as $key => $item) {
            if ($callback($item, $key)) {
                $passed[$key] = $item;
            } else {
                $failed[$key] = $item;
            }
        }
        return tuple($passed, $failed);
    }

    // Filter items where the value is not null.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function whereNotNull<Tk as arraykey, Tv>(
        KeyedContainer<Tk, ?Tv> $array,
    ): dict<Tk, Tv> {
        return Dict\filter_nulls($array);
    }

    // If the given value is not an array and not null, wrap it in one.
    public static function wrap(mixed $value): dict<arraykey, mixed> {
        if ($value is null) return dict[];
        return
            $value is KeyedContainer<_, _> ? dict($value) : dict[0 => $value];
    }

    // The value as a container whose keys can be read: a Hack container,
    // or a Collection's items.
    private static function container(
        mixed $value,
    ): ?KeyedContainer<arraykey, mixed> {
        if ($value is KeyedContainer<_, _>) return $value;
        if ($value is \Illuminate\Support\Collection<_, _>)
            return $value->all();
        return null;
    }

    // The key a container holds for $key. PHP stores decimal integer
    // strings as integer keys, but a Hack dict may hold either form, so
    // the integer form is tried first and then the string.
    private static function heldKey(
        KeyedContainer<arraykey, mixed> $items,
        arraykey $key,
    ): ?arraykey {
        $normalized = self::normalizeKey($key);
        if (C\contains_key($items, $normalized)) return $normalized;
        $text = (string)$key;
        return C\contains_key($items, $text) ? $text : null;
    }

    // PHP stores decimal integer strings as integer keys.
    private static function normalizeKey(arraykey $key): arraykey {
        if ($key is int) return $key;
        $int = (int)$key;
        return (string)$int === $key ? $int : $key;
    }

    // A dot-notation key's segments, as array keys.
    private static function segments(arraykey $key): vec<arraykey> {
        return Vec\map(
            Str\split((string)$key, '.'),
            $segment ==> self::normalizeKey($segment),
        );
    }

    private static function keyList(KeyOrKeys $keys): vec<arraykey> {
        if ($keys is null) return vec[];
        if ($keys is arraykey) return vec[$keys];
        return $keys;
    }

    // PHP's (array) cast: a container's values, nothing for null, or the
    // value alone.
    private static function castToList(
        mixed $value,
        bool $keepKeys = false,
    ): KeyedContainer<arraykey, mixed> {
        if ($value is null) return vec[];
        if ($value is KeyedContainer<_, _>)
            return $keepKeys ? $value : vec($value);
        return vec[$value];
    }

    // The value used as an array key, as PHP converts it.
    private static function arrayKey(mixed $key): arraykey {
        if ($key is arraykey) return self::normalizeKey($key);
        if ($key is null) return '';
        if ($key is bool) return $key ? 1 : 0;
        if ($key is float) return (int)$key;
        if ($key is \StringishObject)
            return self::normalizeKey($key->__toString());
        throw new \InvalidArgumentException('Illegal offset type');
    }

    private static function typeError(
        ?arraykey $key,
        string $expected,
        mixed $value,
    ): \InvalidArgumentException {
        return new \InvalidArgumentException(Str\format(
            'Array value for key [%s] must be %s, %s found.',
            (string)$key,
            $expected,
            \gettype($value) as string,
        ));
    }

    private static function flattenDots(
        KeyedTraversable<arraykey, mixed> $data,
        string $prefix,
        int $currentDepth,
        num $depth,
        inout dict<arraykey, mixed> $results,
    ): void {
        foreach ($data as $key => $value) {
            $newKey = $prefix.(string)$key;
            if (
                $value is KeyedContainer<_, _> &&
                !C\is_empty($value) &&
                $currentDepth < $depth
            ) {
                self::flattenDots(
                    $value,
                    $newKey.'.',
                    $currentDepth + 1,
                    $depth,
                    inout $results,
                );
            } else {
                $results[self::normalizeKey($newKey)] = $value;
            }
        }
    }

    // The array with the dot-notation path removed, or null when nothing
    // was removed.
    private static function forgetPath(
        KeyedContainer<arraykey, mixed> $array,
        vec<arraykey> $parts,
    ): ?dict<arraykey, mixed> {
        $part = $parts[0];
        if (!C\contains_key($array, $part)) return null;
        $array = dict($array);
        if (C\count($parts) === 1) {
            unset($array[$part]);
            return $array;
        }
        $child = $array[$part];
        if (!($child is KeyedContainer<_, _>)) return null;
        $forgotten = self::forgetPath($child, Vec\drop($parts, 1));
        if ($forgotten is null) return null;
        $array[$part] = $forgotten;
        return $array;
    }

    private static function setPath(
        dict<arraykey, mixed> $array,
        vec<arraykey> $segments,
        mixed $value,
        inout dict<arraykey, mixed> $innermost,
    ): dict<arraykey, mixed> {
        $key = $segments[0];
        if (C\count($segments) === 1) {
            $array[$key] = $value;
            $innermost = $array;
            return $array;
        }
        // If the key doesn't exist at this depth, we will just create an
        // empty array to hold the next value, allowing us to create the
        // arrays to hold final values at the correct depth.
        $child = $array[$key] ?? null;
        $child = $child is KeyedContainer<_, _> ? dict($child) : dict[];
        $array[$key] = self::setPath(
            $child,
            Vec\drop($segments, 1),
            $value,
            inout $innermost,
        );
        return $array;
    }

    private static function pluckValue(mixed $item, PluckPath $path): mixed {
        if ($path is null) return $item;
        if ($path is arraykey) {
            return self::dataGet(
                $item,
                $path is string ? self::segments($path) : vec[$path],
            );
        }
        if ($path is vec<_>) return self::dataGet($item, $path);
        return $path($item);
    }

    // Laravel's data_get for segment lists: "*" maps over every item, and
    // "{first}" and "{last}" pick the first and last keys.
    private static function dataGet(mixed $target, vec<arraykey> $key): mixed {
        foreach ($key as $i => $segment) {
            if ($segment === '*') {
                $target = $target is \Illuminate\Support\Collection<_, _>
                    ? $target->all()
                    : $target;
                if (!($target is Traversable<_>)) return null;
                $rest = Vec\drop($key, $i + 1);
                $result = vec[];
                foreach ($target as $item) {
                    $result[] = self::dataGet($item, $rest);
                }
                return
                    C\contains($rest, '*') ? self::collapse($result) : $result;
            }
            if ($segment === '\\*') {
                $segment = '*';
            } else if ($segment === '\\{first}') {
                $segment = '{first}';
            } else if ($segment === '{first}') {
                $segment = C\first_key(self::from($target)) ?? '';
            } else if ($segment === '\\{last}') {
                $segment = '{last}';
            } else if ($segment === '{last}') {
                $segment = C\last_key(self::from($target)) ?? '';
            }
            $items = self::container($target);
            if ($items is null || !C\contains_key($items, $segment))
                return null;
            $target = $items[$segment];
        }
        return $target;
    }

    private static function sortBy<Tk as arraykey, Tv>(
        KeyedContainer<Tk, Tv> $array,
        SortBy $callback,
        bool $descending,
    ): dict<Tk, Tv> {
        if ($callback is vec<_>) return self::sortByMany($array, $callback);
        if ($callback is null) {
            $retrieve = ($value, $_) ==> $value;
        } else if ($callback is string) {
            $segments = self::segments($callback);
            $retrieve = ($value, $_) ==> self::dataGet($value, $segments);
        } else {
            $retrieve = $callback;
        }
        $results = Dict\map_with_key(
            $array,
            ($key, $value) ==> $retrieve($value, $key),
        );
        $sorted = self::stableSort(
            $results,
            $descending
                ? ($a, $b) ==> self::compare($b, $a)
                : ($a, $b) ==> self::compare($a, $b),
        );
        return Dict\map_with_key($sorted, ($key, $_) ==> $array[$key]);
    }

    private static function sortByMany<Tk as arraykey, Tv>(
        KeyedContainer<Tk, Tv> $array,
        vec<SortComparison> $comparisons,
    ): dict<Tk, Tv> {
        return self::stableSort(
            dict($array),
            ($a, $b) ==> {
                foreach ($comparisons as $comparison) {
                    if ($comparison is string) {
                        $segments = self::segments($comparison);
                        $result = self::compare(
                            self::dataGet($a, $segments),
                            self::dataGet($b, $segments),
                        );
                    } else if ($comparison is (string, bool)) {
                        $segments = self::segments($comparison[0]);
                        $left = self::dataGet($a, $segments);
                        $right = self::dataGet($b, $segments);
                        $result = $comparison[1]
                            ? self::compare($left, $right)
                            : self::compare($right, $left);
                    } else {
                        $result = $comparison($a, $b);
                    }
                    if ($result !== 0) return $result;
                }
                return 0;
            },
        );
    }

    // A sort that keeps equal items in their order, as PHP 8's does.
    private static function stableSort<Tk as arraykey, Tv>(
        dict<Tk, Tv> $array,
        (function(Tv, Tv): int) $comparator,
    ): dict<Tk, Tv> {
        $sorted = dict[];
        if (C\is_empty($array)) return $sorted;
        $entries =
            Vec\map_with_key($array, ($key, $value) ==> tuple($key, $value));
        $order = Vec\sort(
            Vec\range(0, C\count($entries) - 1),
            ($a, $b) ==> {
                $result = $comparator($entries[$a][1], $entries[$b][1]);
                return $result !== 0 ? $result : $a - $b;
            },
        );
        foreach ($order as $index) {
            $sorted[$entries[$index][0]] = $entries[$index][1];
        }
        return $sorted;
    }

    private static function sortRecursiveContainer(
        KeyedContainer<arraykey, mixed> $array,
        int $options,
        bool $descending,
    ): KeyedContainer<arraykey, mixed> {
        $items = Dict\map(
            $array,
            $value ==> $value is KeyedContainer<_, _>
                ? self::sortRecursiveContainer($value, $options, $descending)
                : $value,
        );
        $sign = $descending ? -1 : 1;
        if (self::isList($items)) {
            $sorted = vec(self::stableSort(
                $items,
                ($a, $b) ==> $sign * self::compareWith($a, $b, $options),
            ));
            return $array is vec<_> ? $sorted : dict($sorted);
        }
        $keys = Vec\sort(
            Vec\keys($items),
            ($a, $b) ==> $sign * self::compareWith($a, $b, $options),
        );
        $sorted = dict[];
        foreach ($keys as $key) {
            $sorted[$key] = $items[$key];
        }
        return $sorted;
    }

    // sort()'s flags: SORT_REGULAR, SORT_NUMERIC, SORT_STRING and
    // SORT_NATURAL, each optionally with SORT_FLAG_CASE.
    private static function compareWith(mixed $a, mixed $b, int $options): int {
        $caseless = ($options & \SORT_FLAG_CASE) === \SORT_FLAG_CASE;
        switch ($options & ~\SORT_FLAG_CASE) {
            case \SORT_NUMERIC:
                return \floatval($a) <=> \floatval($b);
            case \SORT_STRING:
                return $caseless
                    ? Str\compare_ci(self::stringOf($a), self::stringOf($b)) <=>
                        0
                    : Str\compare(self::stringOf($a), self::stringOf($b)) <=> 0;
            case \SORT_NATURAL:
                return $caseless
                    ? \strnatcasecmp(self::stringOf($a), self::stringOf($b)) <=>
                        0
                    : \strnatcmp(self::stringOf($a), self::stringOf($b)) <=> 0;
            default:
                return self::compare($a, $b);
        }
    }

    // PHP 8's <=>: numeric strings compare as numbers, other strings and
    // numbers compare as strings, null and bools compare as bools, and
    // arrays compare by size and then value by value.
    private static function compare(mixed $a, mixed $b): int {
        if ($a is null && $b is string) return Str\compare('', $b) <=> 0;
        if ($a is string && $b is null) return Str\compare($a, '') <=> 0;
        if ($a is bool || $b is bool || $a is null || $b is null)
            return (self::truthy($a) ? 1 : 0) <=> (self::truthy($b) ? 1 : 0);
        if ($a is num && $b is num) return $a <=> $b;
        if ($a is string && $b is string) {
            if (\is_numeric($a) && \is_numeric($b))
                return (float)$a <=> (float)$b;
            return Str\compare($a, $b) <=> 0;
        }
        if ($a is num && $b is string) {
            return \is_numeric($b)
                ? $a <=> (float)$b
                : Str\compare((string)$a, $b) <=> 0;
        }
        if ($a is string && $b is num) return -self::compare($b, $a);
        $left = self::container($a);
        $right = self::container($b);
        if ($left is nonnull && $right is nonnull) {
            $count = C\count($left) <=> C\count($right);
            if ($count !== 0) return $count;
            foreach ($left as $key => $value) {
                if (!C\contains_key($right, $key)) return 1;
                $result = self::compare($value, $right[$key]);
                if ($result !== 0) return $result;
            }
            return 0;
        }
        if ($left is nonnull) return 1;
        if ($right is nonnull) return -1;
        return Str\compare(self::stringOf($a), self::stringOf($b)) <=> 0;
    }

    private static function inValues(
        mixed $value,
        KeyedContainer<arraykey, mixed> $values,
        bool $strict,
    ): bool {
        return C\any(
            $values,
            $other ==>
                $strict ? $other === $value : self::loose($other, $value),
        );
    }

    // PHP 8's loose == for scalars; containers and objects compare
    // strictly.
    private static function loose(mixed $a, mixed $b): bool {
        if ($a === $b) return true;
        if ($a is null || $b is null)
            return !self::truthy($a is null ? $b : $a);
        if ($a is bool || $b is bool)
            return self::truthy($a) === self::truthy($b);
        if ($a is num && $b is num) return (float)$a === (float)$b;
        if ($a is num && $b is string) {
            return
                \is_numeric($b) ? (float)$a === (float)$b : (string)$a === $b;
        }
        if ($a is string && $b is num) return self::loose($b, $a);
        if ($a is string && $b is string)
            return
                \is_numeric($a) && \is_numeric($b) && (float)$a === (float)$b;
        return false;
    }

    private static function truthy(mixed $value): bool {
        if ($value is null) return false;
        if ($value is bool) return $value;
        if ($value is int) return $value !== 0;
        if ($value is float) return $value !== 0.0;
        if ($value is string) return $value !== '' && $value !== '0';
        if ($value is Container<_>) return !C\is_empty($value);
        return true;
    }

    // The value as implode() writes it.
    private static function stringOf(mixed $value): string {
        if ($value is string) return $value;
        if ($value is int || $value is float) return (string)$value;
        if ($value is bool) return $value ? '1' : '';
        if ($value is \StringishObject) return $value->__toString();
        if ($value is Container<_>) return 'Array';
        return '';
    }
}
