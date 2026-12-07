namespace Illuminate\Support;

use namespace HH\Lib\{C, Dict, Keyset, Math, Str, Vec};

// Laravel's Collection over a typed dict. Methods that take a key name in
// PHP and read it with data_get take an accessor callback here, the way
// the Laravel Go collections take functions, and operators are Laravel's
// operator strings. Operations that build a new collection return a
// Collection rather than static, so subclasses keep their own constructor.
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel subclasses Collection, as SortedMiddleware does. */
class Collection<Tk as arraykey, Tv>
    implements
        \Illuminate\Contracts\Support\Arrayable<Tk, mixed>,
        \IteratorAggregate<Tv>,
        \Countable,
        \JsonSerializable {
    use \Illuminate\Support\Traits\Conditionable;

    protected dict<Tk, Tv> $items;
    protected bool $escapeWhenCastingToString = false;

    public function __construct(KeyedTraversable<Tk, Tv> $items = dict[]) {
        $this->items = dict($items);
    }

    public static function make<Tk2 as arraykey, Tv2>(
        KeyedTraversable<Tk2, Tv2> $items = dict[],
    ): \Illuminate\Support\Collection<Tk2, Tv2> {
        return new \Illuminate\Support\Collection($items);
    }

    // A collection of the value, unless it is already a collection or
    // container.
    public static function wrap(
        mixed $value,
    ): \Illuminate\Support\Collection<arraykey, mixed> {
        if ($value is \Illuminate\Support\Collection<_, _>)
            return new \Illuminate\Support\Collection($value->items);
        if ($value is KeyedContainer<_, _>)
            return new \Illuminate\Support\Collection(dict($value));
        return new \Illuminate\Support\Collection(vec[$value]);
    }

    public static function unwrap(mixed $value): mixed {
        return $value is \Illuminate\Support\Collection<_, _>
            ? $value->all()
            : $value;
    }

    public static function empty<Tk2 as arraykey, Tv2>(
    ): \Illuminate\Support\Collection<Tk2, Tv2> {
        return new \Illuminate\Support\Collection(dict[]);
    }

    // Items 1 through $number, or the callback's result for each.
    public static function times<T>(
        int $number,
        (function(int): T) $callback,
    ): \Illuminate\Support\Collection<int, T> {
        if ($number < 1) return new \Illuminate\Support\Collection(dict[]);
        return new \Illuminate\Support\Collection(
            Vec\map(Vec\range(1, $number), $callback),
        );
    }

    public static function range(
        int $from,
        int $to,
        int $step = 1,
    ): \Illuminate\Support\Collection<int, int> {
        return new \Illuminate\Support\Collection(Vec\range($from, $to, $step));
    }

    public static function fromJson(
        string $json,
        int $depth = 512,
        int $flags = 0,
    ): \Illuminate\Support\Collection<arraykey, mixed> {
        $error = null;
        $decoded =
            \json_decode_with_error($json, inout $error, true, $depth, $flags);
        if ($error is nonnull)
            throw new \UnexpectedValueException($error[1]);
        return self::wrap($decoded);
    }

    public function all(): dict<Tk, Tv> {
        return $this->items;
    }

    public function toBase(): \Illuminate\Support\Collection<Tk, Tv> {
        return new \Illuminate\Support\Collection($this->items);
    }

    public function collect(): \Illuminate\Support\Collection<Tk, Tv> {
        return new \Illuminate\Support\Collection($this->items);
    }

    public function count(): int {
        return C\count($this->items);
    }

    public function isEmpty(): bool {
        return C\is_empty($this->items);
    }

    public function isNotEmpty(): bool {
        return !$this->isEmpty();
    }

    public function keys(): \Illuminate\Support\Collection<int, Tk> {
        return new \Illuminate\Support\Collection(Vec\keys($this->items));
    }

    public function values(): \Illuminate\Support\Collection<int, Tv> {
        return new \Illuminate\Support\Collection(vec($this->items));
    }

    public function getIterator(): \HH\Iterator<Tv> {
        return new \ArrayIterator($this->items);
    }

    // Aggregates

    public function sum(?(function(Tv): ?num) $callback = null): num {
        $total = 0;
        foreach ($this->items as $value) {
            $number =
                $callback is null ? self::number($value) : $callback($value);
            if ($number is nonnull) $total += $number;
        }
        return $total;
    }

    public function avg(?(function(Tv): ?num) $callback = null): ?num {
        $numbers = $this->numbers($callback);
        return C\is_empty($numbers)
            ? null
            : Math\sum_float(Vec\map($numbers, $n ==> (float)$n)) /
            C\count($numbers);
    }

    public function average(?(function(Tv): ?num) $callback = null): ?num {
        return $this->avg($callback);
    }

    public function min(?(function(Tv): ?num) $callback = null): ?num {
        return Math\min($this->numbers($callback));
    }

    public function max(?(function(Tv): ?num) $callback = null): ?num {
        return Math\max($this->numbers($callback));
    }

    public function median(?(function(Tv): ?num) $callback = null): ?num {
        $values = Vec\sort($this->numbers($callback));
        $count = C\count($values);
        if ($count === 0) return null;
        $middle = Math\int_div($count, 2);
        if ($count % 2 === 1) return $values[$middle];
        return ($values[$middle - 1] + $values[$middle]) / 2;
    }

    // The most frequent values, in order of first appearance.
    public function mode(
        ?(function(Tv): ?arraykey) $callback = null,
    ): ?vec<arraykey> {
        $counts = dict[];
        foreach ($this->items as $item) {
            $value = $callback is null ? $item : $callback($item);
            if ($value is null) continue;
            $key = $value is arraykey ? $value : (string)($value as num);
            $counts[$key] = ($counts[$key] ?? 0) + 1;
        }
        if (C\is_empty($counts)) return null;
        $highest = Math\max(vec($counts)) as nonnull;
        return Vec\keys(Dict\filter($counts, $count ==> $count === $highest));
    }

    public function percentage(
        (function(Tv, Tk): bool) $callback,
        int $precision = 2,
    ): ?float {
        if ($this->isEmpty()) return null;
        return Math\round(
            $this->filter($callback)->count() / $this->count() * 100,
            $precision,
        );
    }

    public function countBy(
        ?(function(Tv, Tk): arraykey) $countBy = null,
    ): \Illuminate\Support\Collection<arraykey, int> {
        $counts = dict[];
        foreach ($this->items as $key => $value) {
            $group =
                $countBy is null ? $value as arraykey : $countBy($value, $key);
            $counts[$group] = ($counts[$group] ?? 0) + 1;
        }
        return new \Illuminate\Support\Collection($counts);
    }

    // Lookup

    public function get(Tk $key, ?Tv $default = null): ?Tv {
        return
            C\contains_key($this->items, $key) ? $this->items[$key] : $default;
    }

    public function getOrPut(Tk $key, (function(): Tv) $value): Tv {
        if (C\contains_key($this->items, $key)) return $this->items[$key];
        $resolved = $value();
        $this->items[$key] = $resolved;
        return $resolved;
    }

    public function has(Tk ...$keys): bool {
        return C\every($keys, $key ==> C\contains_key($this->items, $key));
    }

    public function hasAny(Tk ...$keys): bool {
        return C\any($keys, $key ==> C\contains_key($this->items, $key));
    }

    public function first(
        ?(function(Tv, Tk): bool) $callback = null,
        ?Tv $default = null,
    ): ?Tv {
        foreach ($this->items as $key => $value) {
            if ($callback is null || $callback($value, $key)) return $value;
        }
        return $default;
    }

    public function last(
        ?(function(Tv, Tk): bool) $callback = null,
        ?Tv $default = null,
    ): ?Tv {
        return $this->reverse()->first($callback, $default);
    }

    public function firstWhere(
        (function(Tv): mixed) $key,
        mixed $value = true,
        string $operator = '=',
    ): ?Tv {
        return $this->first($this->operatorForWhere($key, $operator, $value));
    }

    public function firstOrFail(
        ?(function(Tv, Tk): bool) $callback = null,
    ): Tv {
        foreach ($this->items as $key => $value) {
            if ($callback is null || $callback($value, $key)) return $value;
        }
        throw new ItemNotFoundException();
    }

    public function sole(?(function(Tv, Tk): bool) $callback = null): Tv {
        $items = $callback is null ? $this : $this->filter($callback);
        $count = $items->count();
        if ($count === 0) throw new ItemNotFoundException();
        if ($count > 1) throw new MultipleItemsFoundException($count);
        return C\firstx($items->items);
    }

    public function hasSole(?(function(Tv, Tk): bool) $callback = null): bool {
        return
            ($callback is null ? $this : $this->filter($callback))->count() ===
                1;
    }

    public function hasMany(?(function(Tv, Tk): bool) $callback = null): bool {
        return
            ($callback is null ? $this : $this->filter($callback))->count() > 1;
    }

    public function containsOneItem(
        ?(function(Tv, Tk): bool) $callback = null,
    ): bool {
        return $this->hasSole($callback);
    }

    public function containsManyItems(
        ?(function(Tv, Tk): bool) $callback = null,
    ): bool {
        return $this->hasMany($callback);
    }

    // The value at $key of the first item.
    public function value<T>((function(Tv): T) $key, ?T $default = null): ?T {
        foreach ($this->items as $item)
            return $key($item);
        return $default;
    }

    public function search(mixed $value, bool $strict = false): ?Tk {
        foreach ($this->items as $key => $item) {
            if ($strict ? $item === $value : self::loose($item, $value))
                return $key;
        }
        return null;
    }

    public function searchUsing((function(Tv, Tk): bool) $callback): ?Tk {
        foreach ($this->items as $key => $item) {
            if ($callback($item, $key)) return $key;
        }
        return null;
    }

    public function before(mixed $value, bool $strict = false): ?Tv {
        $key = $this->search($value, $strict);
        if ($key is null) return null;
        $position = C\find_key(Vec\keys($this->items), $k ==> $k === $key);
        if ($position is null || $position === 0) return null;
        return vec($this->items)[$position - 1];
    }

    public function after(mixed $value, bool $strict = false): ?Tv {
        $key = $this->search($value, $strict);
        if ($key is null) return null;
        $position = C\find_key(Vec\keys($this->items), $k ==> $k === $key);
        $values = vec($this->items);
        if ($position is null || $position === C\count($values) - 1)
            return null;
        return $values[$position + 1];
    }

    // Membership; contains() compares loosely as in_array does.

    public function contains(mixed $value): bool {
        return C\any($this->items, $item ==> self::loose($item, $value));
    }

    public function containsStrict(mixed $value): bool {
        return C\any($this->items, $this->equality($value));
    }

    public function doesntContain(mixed $value): bool {
        return !$this->contains($value);
    }

    public function doesntContainStrict(mixed $value): bool {
        return !$this->containsStrict($value);
    }

    public function some((function(Tv, Tk): bool) $callback): bool {
        foreach ($this->items as $key => $value) {
            if ($callback($value, $key)) return true;
        }
        return false;
    }

    public function every((function(Tv, Tk): bool) $callback): bool {
        foreach ($this->items as $key => $value) {
            if (!$callback($value, $key)) return false;
        }
        return true;
    }

    // Filtering

    public function filter(
        ?(function(Tv, Tk): bool) $callback = null,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return new \Illuminate\Support\Collection(
            $callback is null
                ? Dict\filter($this->items, $value ==> self::truthy($value))
                : Dict\filter_with_key(
                    $this->items,
                    ($key, $value) ==> $callback($value, $key),
                ),
        );
    }

    public function reject(
        (function(Tv, Tk): bool) $callback,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->filter($this->negate($callback));
    }

    public function where(
        (function(Tv): mixed) $key,
        mixed $value = true,
        string $operator = '=',
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->filter($this->operatorForWhere($key, $operator, $value));
    }

    public function whereStrict(
        (function(Tv): mixed) $key,
        mixed $value,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->where($key, $value, '===');
    }

    public function whereNull(
        ?(function(Tv): mixed) $key = null,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->filter(
            ($item, $_) ==> ($key is null ? $item : $key($item)) is null,
        );
    }

    public function whereNotNull(
        ?(function(Tv): mixed) $key = null,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->filter(
            ($item, $_) ==> ($key is null ? $item : $key($item)) is nonnull,
        );
    }

    public function whereIn(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
        bool $strict = false,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        $values = vec($values);
        return $this->filter(
            ($item, $_) ==> self::inValues($key($item), $values, $strict),
        );
    }

    public function whereInStrict(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->whereIn($key, $values, true);
    }

    public function whereNotIn(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
        bool $strict = false,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        $values = vec($values);
        return $this->reject(
            ($item, $_) ==> self::inValues($key($item), $values, $strict),
        );
    }

    public function whereNotInStrict(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->whereNotIn($key, $values, true);
    }

    public function whereBetween(
        (function(Tv): mixed) $key,
        mixed $low,
        mixed $high,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->where($key, $low, '>=')->where($key, $high, '<=');
    }

    public function whereNotBetween(
        (function(Tv): mixed) $key,
        mixed $low,
        mixed $high,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->filter(($item, $_) ==> {
            $value = $key($item);
            return self::spaceship($value, $low) < 0 ||
                self::spaceship($value, $high) > 0;
        });
    }

    public function whereInstanceOf(
        string $class,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->filter(($item, $_) ==> \is_a($item, $class));
    }

    public function except(
        Traversable<Tk> $keys,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        $skip = keyset($keys);
        return new \Illuminate\Support\Collection(
            Dict\filter_keys(
                $this->items,
                $key ==> !C\contains_key($skip, $key),
            ),
        );
    }

    public function only(
        Traversable<Tk> $keys,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        $keep = keyset($keys);
        return new \Illuminate\Support\Collection(
            Dict\filter_keys(
                $this->items,
                $key ==> C\contains_key($keep, $key),
            ),
        );
    }

    // The listed keys of each item, for collections of rows.
    public function select(
        Traversable<arraykey> $keys,
    ): \Illuminate\Support\Collection<Tk, dict<arraykey, mixed>> {
        $keys = vec($keys);
        return $this->map(($item, $_) ==> {
            $row = dict[];
            if (!($item is KeyedContainer<_, _>)) return $row;
            foreach ($keys as $key) {
                if (C\contains_key($item, $key)) $row[$key] = $item[$key];
            }
            return $row;
        });
    }

    public function unique(
        ?(function(Tv, Tk): mixed) $callback = null,
        bool $strict = false,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        $seen = vec[];
        $unique = dict[];
        foreach ($this->items as $key => $value) {
            $id = $callback is null ? $value : $callback($value, $key);
            if (self::inValues($id, $seen, $strict)) continue;
            $seen[] = $id;
            $unique[$key] = $value;
        }
        return new \Illuminate\Support\Collection($unique);
    }

    public function uniqueStrict(
        ?(function(Tv, Tk): mixed) $callback = null,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->unique($callback, true);
    }

    public function duplicates(
        ?(function(Tv): mixed) $callback = null,
        bool $strict = false,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        $callback ??= $this->identity<Tv>();
        $same = $this->duplicateComparator($strict);
        $seen = vec[];
        $duplicates = dict[];
        foreach ($this->items as $key => $value) {
            $id = $callback($value);
            if (C\any($seen, $other ==> $same($other, $id))) {
                $duplicates[$key] = $value;
            } else {
                $seen[] = $id;
            }
        }
        return new \Illuminate\Support\Collection($duplicates);
    }

    public function duplicatesStrict(
        ?(function(Tv): mixed) $callback = null,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->duplicates($callback, true);
    }

    // Set operations

    public function diff(
        Traversable<Tv> $items,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        $other = vec($items);
        return $this->filter(
            ($value, $_) ==> !self::inValues($value, $other, false),
        );
    }

    public function diffUsing(
        Traversable<Tv> $items,
        (function(Tv, Tv): int) $callback,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        $other = vec($items);
        return $this->filter(
            ($value, $_) ==> !C\any($other, $o ==> $callback($value, $o) === 0),
        );
    }

    public function diffAssoc(
        KeyedContainer<Tk, Tv> $items,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->filter(
            ($value, $key) ==> !C\contains_key($items, $key) ||
                !self::loose($items[$key], $value),
        );
    }

    public function diffAssocUsing(
        KeyedContainer<Tk, Tv> $items,
        (function(Tk, Tk): int) $callback,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->filter(($value, $key) ==> {
            foreach ($items as $otherKey => $other) {
                if (
                    $callback($key, $otherKey) === 0 &&
                    self::loose($other, $value)
                )
                    return false;
            }
            return true;
        });
    }

    public function diffKeys(
        KeyedContainer<Tk, mixed> $items,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return new \Illuminate\Support\Collection(
            Dict\filter_keys(
                $this->items,
                $key ==> !C\contains_key($items, $key),
            ),
        );
    }

    public function diffKeysUsing(
        KeyedContainer<Tk, mixed> $items,
        (function(Tk, Tk): int) $callback,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        $others = Vec\keys($items);
        return new \Illuminate\Support\Collection(Dict\filter_keys(
            $this->items,
            $key ==> !C\any($others, $other ==> $callback($key, $other) === 0),
        ));
    }

    public function intersect(
        Traversable<Tv> $items,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        $other = vec($items);
        return $this->filter(
            ($value, $_) ==> self::inValues($value, $other, false),
        );
    }

    public function intersectUsing(
        Traversable<Tv> $items,
        (function(Tv, Tv): int) $callback,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        $other = vec($items);
        return $this->filter(
            ($value, $_) ==> C\any($other, $o ==> $callback($value, $o) === 0),
        );
    }

    public function intersectAssoc(
        KeyedContainer<Tk, Tv> $items,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->filter(
            ($value, $key) ==> C\contains_key($items, $key) &&
                self::loose($items[$key], $value),
        );
    }

    public function intersectAssocUsing(
        KeyedContainer<Tk, Tv> $items,
        (function(Tk, Tk): int) $callback,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->filter(($value, $key) ==> {
            foreach ($items as $otherKey => $other) {
                if (
                    $callback($key, $otherKey) === 0 &&
                    self::loose($other, $value)
                )
                    return true;
            }
            return false;
        });
    }

    public function intersectByKeys(
        KeyedContainer<Tk, mixed> $items,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return new \Illuminate\Support\Collection(
            Dict\filter_keys(
                $this->items,
                $key ==> C\contains_key($items, $key),
            ),
        );
    }

    // array_merge: integer keys are appended and renumbered, string keys
    // are overwritten.
    public function merge(
        KeyedTraversable<Tk, Tv> $items,
    ): \Illuminate\Support\Collection<arraykey, Tv> {
        return new \Illuminate\Support\Collection(
            self::arrayMerge(vec[$this->items, dict($items)]),
        );
    }

    public function mergeRecursive(
        KeyedTraversable<arraykey, mixed> $items,
    ): \Illuminate\Support\Collection<arraykey, mixed> {
        return new \Illuminate\Support\Collection(
            self::mergeRecursiveDicts($this->items, dict($items)),
        );
    }

    public function union(
        KeyedTraversable<Tk, Tv> $items,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        $result = $this->items;
        foreach ($items as $key => $value) {
            if (!C\contains_key($result, $key)) $result[$key] = $value;
        }
        return new \Illuminate\Support\Collection($result);
    }

    public function replace(
        KeyedTraversable<Tk, Tv> $items,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        $result = $this->items;
        foreach ($items as $key => $value)
            $result[$key] = $value;
        return new \Illuminate\Support\Collection($result);
    }

    public function replaceRecursive(
        KeyedTraversable<arraykey, mixed> $items,
    ): \Illuminate\Support\Collection<arraykey, mixed> {
        return new \Illuminate\Support\Collection(
            self::replaceRecursiveDicts($this->items, dict($items)),
        );
    }

    public function combine<T>(
        Traversable<T> $values,
    ): \Illuminate\Support\Collection<arraykey, T> {
        $keys = vec($this->items);
        $values = vec($values);
        invariant(
            C\count($keys) === C\count($values),
            'Both parameters should have an equal number of elements',
        );
        $result = dict[];
        foreach ($keys as $index => $key)
            $result[$key as arraykey] = $values[$index];
        return new \Illuminate\Support\Collection($result);
    }

    public function crossJoin(
        Traversable<Tv> ...$lists
    ): \Illuminate\Support\Collection<int, vec<Tv>> {
        $results = vec[vec[]];
        foreach (
            Vec\concat(
                vec[vec($this->items)],
                Vec\map($lists, $l ==> vec($l)),
            ) as $list
        ) {
            $next = vec[];
            foreach ($results as $product) {
                foreach ($list as $item) {
                    $row = $product;
                    $row[] = $item;
                    $next[] = $row;
                }
            }
            $results = $next;
        }
        return new \Illuminate\Support\Collection($results);
    }

    public function zip(
        Traversable<mixed> ...$items
    ): \Illuminate\Support\Collection<int, vec<mixed>> {
        $items = Vec\map($items, $list ==> vec($list));
        $rows = vec[];
        foreach (vec($this->items) as $index => $value) {
            $row = vec[$value];
            foreach ($items as $list)
                $row[] = $list[$index] ?? null;
            $rows[] = $row;
        }
        return new \Illuminate\Support\Collection($rows);
    }

    // Shape

    public function collapse(): \Illuminate\Support\Collection<int, mixed> {
        $values = vec[];
        foreach ($this->items as $item) {
            if ($item is \Illuminate\Support\Collection<_, _>)
                $item = $item->all();
            if (!($item is Traversable<_>)) continue;
            foreach ($item as $value)
                $values[] = $value;
        }
        return new \Illuminate\Support\Collection($values);
    }

    public function collapseWithKeys(
    ): \Illuminate\Support\Collection<arraykey, mixed> {
        $result = dict[];
        foreach ($this->items as $item) {
            if ($item is \Illuminate\Support\Collection<_, _>)
                $item = $item->all();
            if (!($item is KeyedContainer<_, _>)) continue;
            foreach ($item as $key => $value) {
                /* HAKANA_IGNORE[MixedAnyArrayOffset] Container keys are array keys. */
                $result[$key] = $value;
            }
        }
        return new \Illuminate\Support\Collection($result);
    }

    public function flatten(
        ?int $depth = null,
    ): \Illuminate\Support\Collection<int, mixed> {
        return new \Illuminate\Support\Collection(
            self::flattenValues($this->items, $depth),
        );
    }

    public function flip(): \Illuminate\Support\Collection<arraykey, Tk> {
        $result = dict[];
        foreach ($this->items as $key => $value)
            $result[$value as arraykey] = $key;
        return new \Illuminate\Support\Collection($result);
    }

    public function reverse(): \Illuminate\Support\Collection<Tk, Tv> {
        return new \Illuminate\Support\Collection(Dict\reverse($this->items));
    }

    public function shuffle(): \Illuminate\Support\Collection<int, Tv> {
        return
            new \Illuminate\Support\Collection(Vec\shuffle(vec($this->items)));
    }

    public function random(): Tv {
        invariant(
            !$this->isEmpty(),
            'Cannot take a random item of an empty collection',
        );
        return vec($this->items)[\mt_rand(0, $this->count() - 1)];
    }

    public function pad(
        int $size,
        Tv $value,
    ): \Illuminate\Support\Collection<int, Tv> {
        $values = vec($this->items);
        $missing = Math\abs($size) - C\count($values);
        if ($missing <= 0) return new \Illuminate\Support\Collection($values);
        $padding = Vec\fill($missing, $value);
        return new \Illuminate\Support\Collection(
            $size > 0
                ? Vec\concat($values, $padding)
                : Vec\concat($padding, $values),
        );
    }

    public function multiply(
        int $multiplier,
    ): \Illuminate\Support\Collection<int, Tv> {
        $values = vec[];
        for ($i = 0; $i < $multiplier; $i++)
            foreach ($this->items as $item)
                $values[] = $item;
        return new \Illuminate\Support\Collection($values);
    }

    // Keys with dots for nested containers.
    public function dot(): \Illuminate\Support\Collection<string, mixed> {
        return new \Illuminate\Support\Collection(
            self::dotItems($this->items, ''),
        );
    }

    public function undot(): \Illuminate\Support\Collection<arraykey, mixed> {
        $result = dict[];
        foreach ($this->items as $key => $value)
            $result =
                self::setDotted($result, Str\split((string)$key, '.'), $value);
        return new \Illuminate\Support\Collection($result);
    }

    // Slicing

    public function slice(
        int $offset,
        ?int $length = null,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        $count = $this->count();
        $start = $offset < 0
            ? Math\maxva(0, $count + $offset)
            : Math\minva($offset, $count);
        $end = $length is null
            ? $count
            : ($length < 0 ? $count + $length : $start + $length);
        $result = dict[];
        $position = 0;
        foreach ($this->items as $key => $value) {
            if ($position >= $start && $position < $end) $result[$key] = $value;
            $position++;
        }
        return new \Illuminate\Support\Collection($result);
    }

    public function skip(int $count): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->slice($count);
    }

    public function skipUntil(
        (function(Tv, Tk): bool) $callback,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        $result = dict[];
        $skipping = true;
        foreach ($this->items as $key => $value) {
            if ($skipping && $callback($value, $key)) $skipping = false;
            if (!$skipping) $result[$key] = $value;
        }
        return new \Illuminate\Support\Collection($result);
    }

    public function skipWhile(
        (function(Tv, Tk): bool) $callback,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->skipUntil(($value, $key) ==> !$callback($value, $key));
    }

    public function take(int $limit): \Illuminate\Support\Collection<Tk, Tv> {
        return $limit < 0 ? $this->slice($limit) : $this->slice(0, $limit);
    }

    public function takeUntil(
        (function(Tv, Tk): bool) $callback,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        $result = dict[];
        foreach ($this->items as $key => $value) {
            if ($callback($value, $key)) break;
            $result[$key] = $value;
        }
        return new \Illuminate\Support\Collection($result);
    }

    public function takeWhile(
        (function(Tv, Tk): bool) $callback,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->takeUntil(($value, $key) ==> !$callback($value, $key));
    }

    public function nth(
        int $step,
        int $offset = 0,
    ): \Illuminate\Support\Collection<int, Tv> {
        if ($step < 1)
            throw
                new \InvalidArgumentException('Step value must be at least 1.');
        $values = vec[];
        $position = 0;
        foreach ($this->slice($offset)->items as $item) {
            if ($position % $step === 0) $values[] = $item;
            $position++;
        }
        return new \Illuminate\Support\Collection($values);
    }

    public function forPage(
        int $page,
        int $perPage,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->slice(Math\maxva(0, ($page - 1) * $perPage), $perPage);
    }

    public function chunk(
        int $size,
        bool $preserveKeys = true,
    ): \Illuminate\Support\Collection<
        int,
        \Illuminate\Support\Collection<arraykey, Tv>,
    > {
        if ($size <= 0) return new \Illuminate\Support\Collection(dict[]);
        $chunks = vec[];
        $current = dict[];
        foreach ($this->items as $key => $value) {
            if ($preserveKeys) {
                $current[$key] = $value;
            } else {
                $current[C\count($current)] = $value;
            }
            if (C\count($current) === $size) {
                $chunks[] = new \Illuminate\Support\Collection($current);
                $current = dict[];
            }
        }
        if (!C\is_empty($current))
            $chunks[] = new \Illuminate\Support\Collection($current);
        return new \Illuminate\Support\Collection($chunks);
    }

    // Consecutive runs for which the callback holds against the current
    // chunk.
    public function chunkWhile(
        (function(
            Tv,
            Tk,
            \Illuminate\Support\Collection<Tk, Tv>,
        ): bool) $callback,
    ): \Illuminate\Support\Collection<
        int,
        \Illuminate\Support\Collection<Tk, Tv>,
    > {
        $chunks = vec[];
        $current = null;
        foreach ($this->items as $key => $value) {
            if ($current is nonnull && !$callback($value, $key, $current)) {
                $chunks[] = $current;
                $current = null;
            }
            $current = $current ?? new \Illuminate\Support\Collection(dict[]);
            $current->items[$key] = $value;
        }
        if ($current is nonnull) $chunks[] = $current;
        return new \Illuminate\Support\Collection($chunks);
    }

    public function chunkBy(
        (function(Tv, Tk): mixed) $callback,
    ): \Illuminate\Support\Collection<
        int,
        \Illuminate\Support\Collection<Tk, Tv>,
    > {
        return $this->chunkWhile(($value, $key, $chunk) ==> {
            $lastKey = C\last_keyx($chunk->items);
            return self::loose(
                $callback($value, $key),
                $callback($chunk->items[$lastKey], $lastKey),
            );
        });
    }

    public function sliding(
        int $size = 2,
        int $step = 1,
    ): \Illuminate\Support\Collection<
        int,
        \Illuminate\Support\Collection<Tk, Tv>,
    > {
        if ($size < 1)
            throw
                new \InvalidArgumentException('Size value must be at least 1.');
        if ($step < 1)
            throw
                new \InvalidArgumentException('Step value must be at least 1.');
        $chunks = Math\floor(($this->count() - $size) / $step) + 1;
        return self::times(
            (int)$chunks,
            $number ==> $this->slice(($number - 1) * $step, $size),
        );
    }

    public function split(int $numberOfGroups): \Illuminate\Support\Collection<
        int,
        \Illuminate\Support\Collection<int, Tv>,
    > {
        if ($numberOfGroups < 1)
            throw new \InvalidArgumentException(
                'Number of groups must be at least 1.',
            );
        $values = vec($this->items);
        $groups = vec[];
        $groupSize = Math\int_div(C\count($values), $numberOfGroups);
        $remain = C\count($values) % $numberOfGroups;
        $start = 0;
        for ($i = 0; $i < $numberOfGroups; $i++) {
            $size = $groupSize + ($i < $remain ? 1 : 0);
            if ($size > 0) {
                $groups[] = new \Illuminate\Support\Collection(
                    Vec\slice($values, $start, $size),
                );
                $start += $size;
            }
        }
        return new \Illuminate\Support\Collection($groups);
    }

    public function splitIn(
        int $numberOfGroups,
    ): \Illuminate\Support\Collection<
        int,
        \Illuminate\Support\Collection<arraykey, Tv>,
    > {
        if ($numberOfGroups < 1)
            throw new \InvalidArgumentException(
                'Number of groups must be at least 1.',
            );
        return $this->chunk((int)Math\ceil($this->count() / $numberOfGroups));
    }

    public function partition(
        (function(Tv, Tk): bool) $callback,
    ): \Illuminate\Support\Collection<
        int,
        \Illuminate\Support\Collection<Tk, Tv>,
    > {
        $passed = dict[];
        $failed = dict[];
        foreach ($this->items as $key => $value) {
            if ($callback($value, $key)) {
                $passed[$key] = $value;
            } else {
                $failed[$key] = $value;
            }
        }
        return new \Illuminate\Support\Collection(
            vec[
                new \Illuminate\Support\Collection($passed),
                new \Illuminate\Support\Collection($failed),
            ],
        );
    }

    // Mapping

    public function map<T>(
        (function(Tv, Tk): T) $callback,
    ): \Illuminate\Support\Collection<Tk, T> {
        return new \Illuminate\Support\Collection(
            Dict\map_with_key(
                $this->items,
                ($key, $value) ==> $callback($value, $key),
            ),
        );
    }

    public function mapWithKeys<Tk2 as arraykey, T>(
        (function(Tv, Tk): KeyedContainer<Tk2, T>) $callback,
    ): \Illuminate\Support\Collection<Tk2, T> {
        $result = dict[];
        foreach ($this->items as $key => $value) {
            foreach ($callback($value, $key) as $newKey => $newValue)
                $result[$newKey] = $newValue;
        }
        return new \Illuminate\Support\Collection($result);
    }

    public function mapToDictionary<Tk2 as arraykey, T>(
        (function(Tv, Tk): (Tk2, T)) $callback,
    ): \Illuminate\Support\Collection<Tk2, vec<T>> {
        $result = dict[];
        foreach ($this->items as $key => $value) {
            list($group, $item) = $callback($value, $key);
            $result[$group] ??= vec[];
            $result[$group][] = $item;
        }
        return new \Illuminate\Support\Collection($result);
    }

    public function mapToGroups<Tk2 as arraykey, T>(
        (function(Tv, Tk): (Tk2, T)) $callback,
    ): \Illuminate\Support\Collection<
        Tk2,
        \Illuminate\Support\Collection<int, T>,
    > {
        $groups = dict[];
        foreach ($this->mapToDictionary($callback)->items as $group => $items)
            $groups[$group] = new \Illuminate\Support\Collection($items);
        return new \Illuminate\Support\Collection($groups);
    }

    public function mapSpread<T>(
        (function(mixed...): T) $callback,
    ): \Illuminate\Support\Collection<Tk, T> {
        return $this->map(($item, $key) ==> {
            $arguments = $item is Traversable<_> ? vec($item) : vec[$item];
            $arguments[] = $key;
            return $callback(...$arguments);
        });
    }

    public function flatMap<T>(
        (function(Tv, Tk): Traversable<T>) $callback,
    ): \Illuminate\Support\Collection<int, T> {
        $values = vec[];
        foreach ($this->items as $key => $item) {
            foreach ($callback($item, $key) as $value)
                $values[] = $value;
        }
        return new \Illuminate\Support\Collection($values);
    }

    public function pluck<T>(
        (function(Tv): T) $value,
        ?(function(Tv): arraykey) $key = null,
    ): \Illuminate\Support\Collection<arraykey, T> {
        $result = dict[];
        foreach ($this->items as $item) {
            if ($key is null) {
                $result[C\count($result)] = $value($item);
            } else {
                $result[$key($item)] = $value($item);
            }
        }
        return new \Illuminate\Support\Collection($result);
    }

    public function keyBy(
        (function(Tv, Tk): arraykey) $callback,
    ): \Illuminate\Support\Collection<arraykey, Tv> {
        $result = dict[];
        foreach ($this->items as $key => $value)
            $result[$callback($value, $key)] = $value;
        return new \Illuminate\Support\Collection($result);
    }

    public function groupBy(
        (function(Tv, Tk): arraykey) $groupBy,
        bool $preserveKeys = false,
    ): \Illuminate\Support\Collection<
        arraykey,
        \Illuminate\Support\Collection<arraykey, Tv>,
    > {
        $groups = dict[];
        foreach ($this->items as $key => $value) {
            $group = $groupBy($value, $key);
            $groups[$group] ??= dict[];
            if ($preserveKeys) {
                $groups[$group][$key] = $value;
            } else {
                $groups[$group][C\count($groups[$group])] = $value;
            }
        }
        return new \Illuminate\Support\Collection(
            Dict\map(
                $groups,
                $items ==> new \Illuminate\Support\Collection($items),
            ),
        );
    }

    public function transform((function(Tv, Tk): Tv) $callback): this {
        $this->items = Dict\map_with_key(
            $this->items,
            ($key, $value) ==> $callback($value, $key),
        );
        return $this;
    }

    // Iteration

    // Stops when the callback returns false.
    public function each((function(Tv, Tk): mixed) $callback): this {
        foreach ($this->items as $key => $value) {
            if ($callback($value, $key) === false) break;
        }
        return $this;
    }

    public function eachSpread((function(mixed...): mixed) $callback): this {
        foreach ($this->items as $key => $item) {
            $arguments = $item is Traversable<_> ? vec($item) : vec[$item];
            $arguments[] = $key;
            if ($callback(...$arguments) === false) break;
        }
        return $this;
    }

    // Throws unless every item has one of the types: a get_debug_type name
    // or a class name.
    public function ensure(Traversable<string> $types): this {
        $types = vec($types);
        $position = 0;
        foreach ($this->items as $item) {
            $type = self::debugType($item);
            if (
                !C\any(
                    $types,
                    $allowed ==> $allowed === $type || \is_a($item, $allowed),
                )
            )
                throw new \UnexpectedValueException(Str\format(
                    "Collection should only include [%s] items, but '%s' found at position %d.",
                    Str\join($types, ', '),
                    $type,
                    $position,
                ));
            $position++;
        }
        return $this;
    }

    public function reduce<T>(
        (function(T, Tv, Tk): T) $callback,
        T $initial,
    ): T {
        $carry = $initial;
        foreach ($this->items as $key => $value)
            $carry = $callback($carry, $value, $key);
        return $carry;
    }

    public function reduceWithKeys<T>(
        (function(T, Tv, Tk): T) $callback,
        T $initial,
    ): T {
        return $this->reduce($callback, $initial);
    }

    // Hands the same carry to each call, for mutable carries such as Ref.
    public function reduceInto<T>(
        T $initial,
        (function(T, Tv, Tk): mixed) $callback,
    ): T {
        foreach ($this->items as $key => $value)
            $callback($initial, $value, $key);
        return $initial;
    }

    public function reduceSpread(
        (function(mixed...): vec<mixed>) $callback,
        mixed ...$initial
    ): vec<mixed> {
        $carry = vec($initial);
        foreach ($this->items as $key => $value) {
            $arguments = $carry;
            $arguments[] = $value;
            $arguments[] = $key;
            $carry = $callback(...$arguments);
        }
        return $carry;
    }

    public function pipe<T>((function(this): T) $callback): T {
        return $callback($this);
    }

    public function pipeThrough(
        vec<(function(mixed): mixed)> $callbacks,
    ): mixed {
        $carry = $this;
        foreach ($callbacks as $callback)
            $carry = $callback($carry);
        return $carry;
    }

    public function tap((function(this): mixed) $callback): this {
        $callback($this);
        return $this;
    }

    public function whenEmpty(
        (function(this): mixed) $callback,
        ?(function(this): mixed) $default = null,
    ): this {
        return $this->when(
            $this->isEmpty(),
            ($_, $_) ==> $callback($this),
            $default is null ? null : ($_, $_) ==> $default($this),
        );
    }

    public function whenNotEmpty(
        (function(this): mixed) $callback,
        ?(function(this): mixed) $default = null,
    ): this {
        return $this->when(
            $this->isNotEmpty(),
            ($_, $_) ==> $callback($this),
            $default is null ? null : ($_, $_) ==> $default($this),
        );
    }

    public function unlessEmpty(
        (function(this): mixed) $callback,
        ?(function(this): mixed) $default = null,
    ): this {
        return $this->whenNotEmpty($callback, $default);
    }

    public function unlessNotEmpty(
        (function(this): mixed) $callback,
        ?(function(this): mixed) $default = null,
    ): this {
        return $this->whenEmpty($callback, $default);
    }

    // Ordering

    public function sort(
        ?(function(Tv, Tv): int) $callback = null,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return new \Illuminate\Support\Collection(Dict\sort(
            $this->items,
            $callback ?? (($a, $b) ==> self::spaceship($a, $b)),
        ));
    }

    public function sortDesc(): \Illuminate\Support\Collection<Tk, Tv> {
        return new \Illuminate\Support\Collection(
            Dict\sort($this->items, ($a, $b) ==> self::spaceship($b, $a)),
        );
    }

    public function sortBy(
        (function(Tv, Tk): mixed) $callback,
        bool $descending = false,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->sortByMany(vec[tuple($callback, !$descending)]);
    }

    // Sorts by each (accessor, ascending) pair in turn, falling through to
    // the next pair on ties. Laravel also accepts comparison callbacks and
    // property names here.
    protected function sortByMany(
        vec<((function(Tv, Tk): mixed), bool)> $comparisons = vec[],
    ): \Illuminate\Support\Collection<Tk, Tv> {
        $sortKeys = Dict\map_with_key(
            $this->items,
            ($key, $value) ==> Vec\map(
                $comparisons,
                $comparison ==> $comparison[0]($value, $key),
            ),
        );
        $ordered = Dict\sort($sortKeys, ($a, $b) ==> {
            foreach ($comparisons as $index => list($_, $ascending)) {
                $result = $ascending
                    ? self::spaceship($a[$index], $b[$index])
                    : self::spaceship($b[$index], $a[$index]);
                if ($result !== 0) return $result;
            }
            return 0;
        });
        return new \Illuminate\Support\Collection(
            Dict\map_with_key($ordered, ($key, $_) ==> $this->items[$key]),
        );
    }

    public function sortByDesc(
        (function(Tv, Tk): mixed) $callback,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->sortBy($callback, true);
    }

    public function sortKeys(
        bool $descending = false,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return new \Illuminate\Support\Collection(Dict\sort_by_key(
            $this->items,
            ($a, $b) ==>
                $descending ? self::spaceship($b, $a) : self::spaceship($a, $b),
        ));
    }

    public function sortKeysDesc(): \Illuminate\Support\Collection<Tk, Tv> {
        return $this->sortKeys(true);
    }

    public function sortKeysUsing(
        (function(Tk, Tk): int) $callback,
    ): \Illuminate\Support\Collection<Tk, Tv> {
        return new \Illuminate\Support\Collection(
            Dict\sort_by_key($this->items, $callback),
        );
    }

    // Mutation

    public function push(Tv ...$values): this where Tk super int {
        foreach ($values as $value) {
            /* HAKANA_IGNORE[InvalidPropertyAssignmentValue] Tk takes ints here (where Tk super int). */
            $this->items[self::nextIndex($this->items)] = $value;
        }
        return $this;
    }

    public function add(Tv $item): this where Tk super int {
        /* HAKANA_IGNORE[InvalidPropertyAssignmentValue] Tk takes ints here (where Tk super int). */
        $this->items[self::nextIndex($this->items)] = $item;
        return $this;
    }

    // Without a key, integer keys are renumbered as array_unshift does, so
    // the collection's key type must take ints; string-keyed collections
    // prepend with put() and union().
    public function prepend(Tv $value, ?Tk $key = null): this
    where
        Tk super int {
        if ($key is nonnull) {
            $this->items = Dict\merge(dict[$key => $value], $this->items);
            return $this;
        }
        $result = dict[0 => $value];
        $index = 0;
        foreach ($this->items as $itemKey => $item) {
            if ($itemKey is int) {
                $index++;
                $result[$index] = $item;
            } else {
                $result[$itemKey] = $item;
            }
        }
        /* HAKANA_IGNORE[InvalidPropertyAssignmentValue] Tk takes ints here (where Tk super int). */
        $this->items = $result;
        return $this;
    }

    public function unshift(Tv ...$values): this where Tk super int {
        /* HAKANA_IGNORE[InvalidPropertyAssignmentValue] Tk takes ints here (where Tk super int). */
        $this->items = dict(Vec\concat($values, vec($this->items)));
        return $this;
    }

    public function concat(
        Traversable<Tv> $source,
    ): \Illuminate\Support\Collection<arraykey, Tv> {
        $result = dict[];
        foreach ($this->items as $key => $value)
            $result[$key] = $value;
        foreach ($source as $value)
            $result[self::nextIndex($result)] = $value;
        return new \Illuminate\Support\Collection($result);
    }

    public function put(Tk $key, Tv $value): this {
        $this->items[$key] = $value;
        return $this;
    }

    public function pull(Tk $key, ?Tv $default = null): ?Tv {
        $value = $this->get($key, $default);
        unset($this->items[$key]);
        return $value;
    }

    public function forget(Tk ...$keys): this {
        foreach ($keys as $key)
            unset($this->items[$key]);
        return $this;
    }

    public function pop(): ?Tv {
        if ($this->isEmpty()) return null;
        $key = C\last_keyx($this->items);
        $value = $this->items[$key];
        unset($this->items[$key]);
        return $value;
    }

    public function shift(): ?Tv {
        if ($this->isEmpty()) return null;
        $key = C\first_keyx($this->items);
        $value = $this->items[$key];
        unset($this->items[$key]);
        return $value;
    }

    // Removes $length items at $offset, inserting $replacement, and returns
    // the removed items. Keys are renumbered, as array_splice does.
    public function splice(
        int $offset,
        ?int $length = null,
        Traversable<Tv> $replacement = vec[],
    ): \Illuminate\Support\Collection<int, Tv> where Tk super int {
        $values = vec($this->items);
        $count = C\count($values);
        $start = $offset < 0
            ? Math\maxva(0, $count + $offset)
            : Math\minva($offset, $count);
        $end = $length is null
            ? $count
            : (
                $length < 0
                    ? Math\maxva($start, $count + $length)
                    : Math\minva($count, $start + $length)
            );
        $removed = Vec\slice($values, $start, $end - $start);
        /* HAKANA_IGNORE[InvalidPropertyAssignmentValue] Tk takes ints here (where Tk super int). */
        $this->items = dict(Vec\concat(
            Vec\take($values, $start),
            vec($replacement),
            Vec\drop($values, $end),
        ));
        return new \Illuminate\Support\Collection($removed);
    }

    // Array-style access, without ArrayAccess.

    public function offsetExists(Tk $offset): bool {
        return C\contains_key($this->items, $offset);
    }

    public function offsetGet(Tk $offset): Tv {
        return $this->items[$offset];
    }

    // Appending without a key is push().
    public function offsetSet(Tk $offset, Tv $value): void {
        $this->items[$offset] = $value;
    }

    public function offsetUnset(Tk $offset): void {
        unset($this->items[$offset]);
    }

    // Output

    public function implode(
        string $glue,
        ?(function(Tv, Tk): mixed) $value = null,
    ): string {
        return Str\join(
            Vec\map_with_key(
                $this->items,
                ($key, $item) ==> self::stringOf(
                    $value is null ? $item : $value($item, $key),
                ),
            ),
            $glue,
        );
    }

    public function join(string $glue, string $finalGlue = ''): string {
        $values = Vec\map(vec($this->items), $item ==> self::stringOf($item));
        if ($finalGlue === '') return Str\join($values, $glue);
        $count = C\count($values);
        if ($count === 0) return '';
        if ($count === 1) return $values[0];
        return Str\join(Vec\take($values, $count - 1), $glue).
            $finalGlue.
            C\lastx($values);
    }

    public function toArray(): dict<Tk, mixed> {
        return Dict\map($this->items, $value ==> self::arrayable($value));
    }

    // A JSON list when the keys run 0..n-1, as PHP encodes a list array.
    public function jsonSerialize(): mixed {
        $values = Dict\map(
            $this->items,
            $value ==> {
                if ($value is \JsonSerializable) return $value->jsonSerialize();
                return self::arrayable($value);
            },
        );
        return Vec\keys($values) === Vec\range(0, C\count($values) - 1) ||
            C\is_empty($values)
            ? vec($values)
            : $values;
    }

    public function toJson(int $options = 0): string {
        $error = null;
        $json = \json_encode_with_error(
            $this->jsonSerialize(),
            inout $error,
            $options,
        );
        if ($error is nonnull) throw new \UnexpectedValueException($error[1]);
        return (string)$json;
    }

    public function toPrettyJson(int $options = 0): string {
        return $this->toJson(\JSON_PRETTY_PRINT | $options);
    }

    public function __toString(): string {
        $json = $this->toJson();
        return $this->escapeWhenCastingToString
            ? \htmlspecialchars($json, \ENT_QUOTES, 'UTF-8')
            : $json;
    }

    public function escapeWhenCastingToString(bool $escape = true): this {
        $this->escapeWhenCastingToString = $escape;
        return $this;
    }

    public function dump(): this {
        \var_dump($this->all());
        return $this;
    }

    // Helpers

    private function numbers(?(function(Tv): ?num) $callback): vec<num> {
        $numbers = vec[];
        foreach ($this->items as $value) {
            $number =
                $callback is null ? self::number($value) : $callback($value);
            if ($number is nonnull) $numbers[] = $number;
        }
        return $numbers;
    }

    private static function number(mixed $value): ?num {
        if ($value is num) return $value;
        if ($value is string && \is_numeric($value)) return (float)$value;
        return null;
    }

    // Laravel's operatorForWhere over an accessor.
    protected function operatorForWhere<T>(
        (function(T): mixed) $key,
        string $operator,
        mixed $value,
    ): (function(T, mixed): bool) {
        return ($item, $_) ==> {
            $retrieved = $key($item);
            switch ($operator) {
                case '!=':
                case '<>':
                    return !self::loose($retrieved, $value);
                case '<':
                    return self::spaceship($retrieved, $value) < 0;
                case '>':
                    return self::spaceship($retrieved, $value) > 0;
                case '<=':
                    return self::spaceship($retrieved, $value) <= 0;
                case '>=':
                    return self::spaceship($retrieved, $value) >= 0;
                case '===':
                    return $retrieved === $value;
                case '!==':
                    return $retrieved !== $value;
                case '<=>':
                    return self::spaceship($retrieved, $value) !== 0;
                default:
                    return self::loose($retrieved, $value);
            }
        };
    }

    // A callback inverting the given one.
    protected function negate<T1, T2>(
        (function(T1, T2): bool) $callback,
    ): (function(T1, T2): bool) {
        return ($first, $second) ==> !$callback($first, $second);
    }

    // A callback that strictly compares items with the value.
    protected function equality(mixed $value): (function(mixed): bool) {
        return $item ==> $item === $value;
    }

    protected function identity<T>(): (function(T): T) {
        return $value ==> $value;
    }

    // Strict (===) or loose (PHP ==) comparison for duplicate detection.
    protected function duplicateComparator(bool $strict): (function(
        mixed,
        mixed,
    ): bool) {
        return
            $strict ? ($a, $b) ==> $a === $b : ($a, $b) ==> self::loose($a, $b);
    }

    private static function inValues(
        mixed $value,
        vec<mixed> $values,
        bool $strict,
    ): bool {
        return C\any(
            $values,
            $other ==>
                $strict ? $other === $value : self::loose($other, $value),
        );
    }

    // PHP's loose == for scalars; containers and objects compare strictly.
    private static function loose(mixed $a, mixed $b): bool {
        if ($a === $b) return true;
        if ($a is null || $b is null)
            return !self::truthy($a is null ? $b : $a);
        if ($a is bool || $b is bool)
            return self::truthy($a) === self::truthy($b);
        if ($a is num && $b is num) return (float)$a === (float)$b;
        if ($a is num && $b is string)
            return
                \is_numeric($b) ? (float)$a === (float)$b : (string)$a === $b;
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

    private static function spaceship(mixed $a, mixed $b): int {
        if ($a is num && $b is num) return $a < $b ? -1 : ($a > $b ? 1 : 0);
        if ($a is null && $b is null) return 0;
        if ($a is null) return -1;
        if ($b is null) return 1;
        if ($a is bool && $b is bool) return (int)$a - (int)$b;
        if (self::number($a) is nonnull && self::number($b) is nonnull)
            return self::spaceship(self::number($a), self::number($b));
        return Str\compare(self::stringOf($a), self::stringOf($b)) <=> 0;
    }

    private static function stringOf(mixed $value): string {
        if ($value is string) return $value;
        if ($value is int || $value is float) return (string)$value;
        if ($value is bool) return $value ? '1' : '';
        if ($value is null) return '';
        if ($value is \StringishObject) return $value->__toString();
        return '';
    }

    private static function arrayable(mixed $value): mixed {
        if ($value is \Illuminate\Contracts\Support\Arrayable<_, _>)
            return $value->toArray();
        return $value;
    }

    private static function debugType(mixed $value): string {
        if ($value is null) return 'null';
        if ($value is bool) return 'bool';
        if ($value is int) return 'int';
        if ($value is float) return 'float';
        if ($value is string) return 'string';
        if ($value is vec<_>) return 'vec';
        if ($value is dict<_, _>) return 'dict';
        if ($value is keyset<_>) return 'keyset';
        if (\is_object($value)) return \get_class($value);
        return (string)\gettype($value);
    }

    private static function flattenValues(
        KeyedTraversable<arraykey, mixed> $items,
        ?int $depth,
    ): vec<mixed> {
        $result = vec[];
        foreach ($items as $item) {
            $container = $item is \Illuminate\Support\Collection<_, _>
                ? $item->all()
                : $item;
            if (!($container is KeyedContainer<_, _>)) {
                $result[] = $item;
            } else if ($depth === 1) {
                foreach ($container as $value)
                    $result[] = $value;
            } else {
                $nested = dict($container);
                foreach (
                    self::flattenValues(
                        $nested,
                        $depth is null ? null : $depth - 1,
                    ) as $value
                )
                    $result[] = $value;
            }
        }
        return $result;
    }

    private static function nextIndex(
        KeyedContainer<arraykey, mixed> $items,
    ): int {
        $next = 0;
        foreach ($items as $key => $_) {
            if ($key is int && $key >= $next) $next = $key + 1;
        }
        return $next;
    }

    private static function arrayMerge<T>(
        vec<KeyedContainer<arraykey, T>> $arrays,
    ): dict<arraykey, T> {
        $result = dict[];
        foreach ($arrays as $array) {
            foreach ($array as $key => $value) {
                if ($key is int) {
                    $result[self::nextIndex($result)] = $value;
                } else {
                    $result[$key] = $value;
                }
            }
        }

        return $result;
    }

    private static function mergeRecursiveDicts(
        KeyedContainer<arraykey, mixed> $base,
        KeyedContainer<arraykey, mixed> $extra,
    ): dict<arraykey, mixed> {
        $result = dict($base);
        foreach ($extra as $key => $value) {
            if ($key is int) {
                $result[self::nextIndex($result)] = $value;
                continue;
            }
            if (!C\contains_key($result, $key)) {
                $result[$key] = $value;
                continue;
            }
            $existing = $result[$key];
            $left = $existing is KeyedContainer<_, _>
                ? dict($existing)
                : dict[0 => $existing];
            $right = $value is KeyedContainer<_, _>
                ? dict($value)
                : dict[0 => $value];
            $result[$key] = self::mergeRecursiveDicts($left, $right);
        }
        return $result;
    }

    private static function replaceRecursiveDicts(
        KeyedContainer<arraykey, mixed> $base,
        KeyedContainer<arraykey, mixed> $extra,
    ): dict<arraykey, mixed> {
        $result = dict($base);
        foreach ($extra as $key => $value) {
            $existing = $result[$key] ?? null;
            $result[$key] = $existing is KeyedContainer<_, _> &&
                $value is KeyedContainer<_, _>
                ? self::replaceRecursiveDicts(dict($existing), dict($value))
                : $value;
        }
        return $result;
    }

    private static function dotItems(
        KeyedTraversable<arraykey, mixed> $items,
        string $prefix,
    ): dict<string, mixed> {
        $result = dict[];
        foreach ($items as $key => $value) {
            $name = $prefix.(string)$key;
            if ($value is KeyedContainer<_, _> && !C\is_empty($value)) {
                $nested = dict($value);
                foreach (self::dotItems($nested, $name.'.') as $k => $v)
                    $result[$k] = $v;
            } else {
                $result[$name] = $value;
            }
        }
        return $result;
    }

    private static function setDotted(
        dict<arraykey, mixed> $target,
        vec<string> $path,
        mixed $value,
    ): dict<arraykey, mixed> {
        $segment = $path[0];
        $key = \ctype_digit($segment) ? (int)$segment : $segment;
        if (C\count($path) === 1) {
            $target[$key] = $value;
            return $target;
        }
        $child = $target[$key] ?? dict[];
        $child = $child is dict<_, _> ? dict($child) : dict[];
        $target[$key] = self::setDotted($child, Vec\drop($path, 1), $value);
        return $target;
    }
}
