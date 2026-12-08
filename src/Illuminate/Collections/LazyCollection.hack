namespace Illuminate\Support;

use namespace HH\Lib\{C, Dict, Math, Vec};
use type HH\Lib\Ref;

// Laravel's LazyCollection over a generator function, which is called
// afresh for each enumeration, as Laravel's closure sources are. Methods
// mirror the Collection port: key-name arguments take accessor callbacks,
// where keeps Laravel's operator strings, and nested results (chunks,
// groups, rows) have the Collection port's shapes. Methods that Laravel
// passes through to an eager Collection do so here, inside a generator
// function, so they still wait for enumeration.
//
// HHVM generators start on their first next() (PHP's start on the first
// valid() or current()), so getIterator() returns an unstarted generator
// for foreach, and code that steps an iterator by hand calls next() once
// before reading it.
final class LazyCollection<Tk as arraykey, Tv>
    implements
        \Illuminate\Contracts\Support\Arrayable<Tk, mixed>,
        \IteratorAggregate<Tv>,
        \Countable,
        \JsonSerializable,
        \Illuminate\Contracts\Support\CanBeEscapedWhenCastToString {
    use \Illuminate\Support\Traits\EnumeratesValues<Tk, Tv>;

    // The items of an array-backed collection, so count() and all() need
    // not enumerate, as Laravel keeps array sources.
    private ?dict<Tk, Tv> $array = null;

    // A generator function, or any function returning a traversable.
    public function __construct(
        private (function(): KeyedTraversable<Tk, Tv>) $source,
    ) {}

    // A collection of the container's items. Generators can't be
    // enumerated twice, so pass a generator function to the constructor
    // instead; a Collection's items come from Collection::lazy().
    public static function make<Tk2 as arraykey, Tv2>(
        KeyedTraversable<Tk2, Tv2> $items = dict[],
    ): LazyCollection<Tk2, Tv2> {
        if ($items is \Generator<_, _, _>)
            throw new \InvalidArgumentException(
                'Generators should not be passed directly to LazyCollection. Instead, pass a generator function.',
            );
        $array = dict($items);
        $collection = new LazyCollection(() ==> $array);
        $collection->array = $array;
        return $collection;
    }

    // A lazy collection of the value, unless it is already one: a
    // LazyCollection is enumerated through, a Collection or container
    // supplies its items, and any other value is the only item.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function wrap(mixed $value): LazyCollection<arraykey, mixed> {
        if ($value is LazyCollection<_, _>)
            return new LazyCollection(() ==> $value->getIterator());
        if ($value is \Illuminate\Support\Collection<_, _>)
            return LazyCollection::make($value->all());
        if ($value is KeyedContainer<_, _>) return LazyCollection::make($value);
        return LazyCollection::make(vec[$value]);
    }

    public static function empty<Tk2 as arraykey, Tv2>(
    ): LazyCollection<Tk2, Tv2> {
        return LazyCollection::make(dict[]);
    }

    // Items 1 through $number, or the callback's result for each.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function times<T>(
        int $number,
        (function(int): T) $callback,
    ): LazyCollection<int, T> {
        return new LazyCollection((): \Generator<int, T, void> ==> {
            for ($i = 1; $i <= $number; $i++)
                yield $i - 1 => $callback($i);
        });
    }

    // The numbers from $from to $to, counting down when $to is smaller.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function range(
        int $from,
        int $to,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $step = 1,
    ): LazyCollection<int, int> {
        if ($step === 0)
            throw new \InvalidArgumentException('Step value cannot be zero.');
        $step = Math\abs($step);
        return new LazyCollection((): \Generator<int, int, void> ==> {
            if ($from <= $to) {
                for ($number = $from; $number <= $to; $number += $step)
                    yield $number;
            } else {
                for ($number = $from; $number >= $to; $number -= $step)
                    yield $number;
            }
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function fromJson(
        string $json,
        int $depth = 512,
        int $flags = 0,
    ): LazyCollection<arraykey, mixed> {
        return LazyCollection::make(
            \Illuminate\Support\Collection::fromJson($json, $depth, $flags)
                ->all(),
        );
    }

    // Enumeration

    public function getIterator(): \Generator<Tk, Tv, void> {
        return $this->makeIterator($this->source);
    }

    // Laravel's makeIterator: a fresh generator over the source function's
    // items.
    protected function makeIterator(
        (function(): KeyedTraversable<Tk, Tv>) $source,
    ): \Generator<Tk, Tv, void> {
        foreach ($source() as $key => $value)
            yield $key => $value;
    }

    // Laravel's newInstance, over a generator function.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function newInstance(
        (function(): KeyedTraversable<Tk, Tv>) $items,
    ): LazyCollection<Tk, Tv> {
        return new LazyCollection($items);
    }

    // Later items replace earlier ones with the same key, as with
    // iterator_to_array.
    public function all(): dict<Tk, Tv> {
        return $this->array ?? dict($this->getIterator());
    }

    // A lazy collection of the items, enumerated once now.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function eager(): LazyCollection<Tk, Tv> {
        return LazyCollection::make($this->all());
    }

    // Enumerates the source once, as the items are first needed, and
    // replays the cached items to later enumerations.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function remember(): LazyCollection<Tk, Tv> {
        $iterator = $this->getIterator();
        $started = new Ref(false);
        $iteratorIndex = new Ref(0);
        $cache = new Ref(vec<(Tk, Tv)>[]);
        return new LazyCollection(() ==> {
            for ($index = 0; true; $index++) {
                if ($index < C\count($cache->value)) {
                    list($key, $value) = $cache->value[$index];
                    yield $key => $value;
                    continue;
                }
                if (!$started->value) {
                    $iterator->next();
                    $started->value = true;
                } else if ($iteratorIndex->value < $index) {
                    if ($iterator->valid()) $iterator->next();
                    $iteratorIndex->value++;
                }
                if (!$iterator->valid()) break;
                $entry = tuple($iterator->key(), $iterator->current());
                $cache->value[] = $entry;
                yield $entry[0] => $entry[1];
            }
        });
    }

    public function count(): int {
        $array = $this->array;
        if ($array is nonnull) return C\count($array);
        $count = 0;
        foreach ($this->getIterator() as $_)
            $count++;
        return $count;
    }

    public function isEmpty(): bool {
        return !$this->startedIterator()->valid();
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function keys(): LazyCollection<int, Tk> {
        return new LazyCollection((): \Generator<int, Tk, void> ==> {
            foreach ($this->getIterator() as $key => $_)
                yield $key;
        });
    }

    public function values(): LazyCollection<int, Tv> {
        return new LazyCollection((): \Generator<int, Tv, void> ==> {
            foreach ($this->getIterator() as $value)
                yield $value;
        });
    }

    // Aggregates, which enumerate the whole collection.

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function median(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(Tv): ?num) $key = null,
    ): ?num {
        return $this->collect()->median($key);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function mode(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(Tv): ?arraykey) $key = null,
    ): ?vec<arraykey> {
        return $this->collect()->mode($key);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function countBy(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(Tv, Tk): arraykey) $countBy = null,
    ): LazyCollection<arraykey, int> {
        return new LazyCollection(() ==> {
            $counts = dict[];
            foreach ($this->getIterator() as $key => $value) {
                $group = $countBy is null
                    ? $value as arraykey
                    : $countBy($value, $key);
                $counts[$group] = ($counts[$group] ?? 0) + 1;
            }
            foreach ($counts as $group => $count)
                yield $group => $count;
        });
    }

    // Lookup

    // The first item whose key loosely equals $key.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function get(
        Tk $key,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?Tv $default = null,
    ): ?Tv {
        foreach ($this->getIterator() as $outerKey => $value) {
            if (self::loose($outerKey, $key)) return $value;
        }
        return $default;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function has(Tk ...$key): bool {
        $remaining = keyset($key);
        foreach ($this->getIterator() as $entryKey => $_) {
            unset($remaining[$entryKey]);
            if (C\is_empty($remaining)) return true;
        }
        return false;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function hasAny(Tk ...$key): bool {
        $wanted = keyset($key);
        foreach ($this->getIterator() as $entryKey => $_) {
            if (C\contains_key($wanted, $entryKey)) return true;
        }
        return false;
    }

    public function first(
        ?(function(Tv, Tk): bool) $callback = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?Tv $default = null,
    ): ?Tv {
        if ($callback is null) {
            $iterator = $this->startedIterator();
            return $iterator->valid() ? $iterator->current() : $default;
        }
        foreach ($this->getIterator() as $key => $value) {
            if ($callback($value, $key)) return $value;
        }
        return $default;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function last(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(Tv, Tk): bool) $callback = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?Tv $default = null,
    ): ?Tv {
        $found = false;
        $needle = $default;
        foreach ($this->getIterator() as $key => $value) {
            if ($callback is null || $callback($value, $key)) {
                $found = true;
                $needle = $value;
            }
        }
        return $found ? $needle : $default;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function firstOrFail(
        ?(function(Tv, Tk): bool) $key = null,
    ): Tv {
        return ($key is null ? $this : $this->filter($key))
            ->take(1)
            ->collect()
            ->firstOrFail();
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function sole(?(function(Tv, Tk): bool) $key = null): Tv {
        return ($key is null ? $this : $this->filter($key))
            ->take(2)
            ->values()
            ->collect()
            ->sole();
    }

    public function hasSole(?(function(Tv, Tk): bool) $key = null): bool {
        return ($key is null ? $this : $this->filter($key))
            ->take(2)
            ->count() ===
            1;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function containsOneItem(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(Tv, Tk): bool) $callback = null,
    ): bool {
        return $this->hasSole($callback);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function containsManyItems(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(Tv, Tk): bool) $callback = null,
    ): bool {
        return $this->hasMany($callback);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function search(
        mixed $value,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $strict = false,
    ): ?Tk {
        foreach ($this->getIterator() as $key => $item) {
            if ($strict ? $item === $value : self::loose($item, $value))
                return $key;
        }
        return null;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function searchUsing((function(Tv, Tk): bool) $callback): ?Tk {
        foreach ($this->getIterator() as $key => $item) {
            if ($callback($item, $key)) return $key;
        }
        return null;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function before(mixed $value, bool $strict = false): ?Tv {
        $previous = null;
        foreach ($this->getIterator() as $item) {
            if ($strict ? $item === $value : self::loose($item, $value))
                return $previous;
            $previous = $item;
        }
        return null;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function after(mixed $value, bool $strict = false): ?Tv {
        $found = false;
        foreach ($this->getIterator() as $item) {
            if ($found) return $item;
            if ($strict ? $item === $value : self::loose($item, $value))
                $found = true;
        }
        return null;
    }

    // Membership; contains() compares loosely as in_array does.

    public function contains(mixed $key): bool {
        foreach ($this->getIterator() as $item) {
            if (self::loose($item, $key)) return true;
        }
        return false;
    }

    public function containsStrict(mixed $key): bool {
        foreach ($this->getIterator() as $item) {
            if ($item === $key) return true;
        }
        return false;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function doesntContain(mixed $key): bool {
        return !$this->contains($key);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function doesntContainStrict(mixed $key): bool {
        return !$this->containsStrict($key);
    }

    // Filtering

    public function filter(
        ?(function(Tv, Tk): bool) $callback = null,
    ): LazyCollection<Tk, Tv> {
        return new LazyCollection(() ==> {
            foreach ($this->getIterator() as $key => $value) {
                if (
                    $callback is null
                        ? self::truthy($value)
                        : $callback($value, $key)
                )
                    yield $key => $value;
            }
        });
    }

    // Without a callback, rejects the truthy items.
    public function reject(
        ?(function(Tv, Tk): bool) $callback = null,
    ): LazyCollection<Tk, Tv> {
        return $this->filter(
            $callback is null
                ? ($value, $_) ==> !self::truthy($value)
                : $this->negate($callback),
        );
    }

    public function where(
        (function(Tv): mixed) $key,
        mixed $value = true,
        string $operator = '=',
    ): LazyCollection<Tk, Tv> {
        return $this->filter($this->operatorForWhere($key, $operator, $value));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whereStrict(
        (function(Tv): mixed) $key,
        mixed $value,
    ): LazyCollection<Tk, Tv> {
        return $this->where($key, $value, '===');
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whereNull(
        ?(function(Tv): mixed) $key = null,
    ): LazyCollection<Tk, Tv> {
        $retrieve = $this->valueRetriever($key);
        return $this->filter(($item, $_) ==> $retrieve($item) is null);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whereNotNull(
        ?(function(Tv): mixed) $key = null,
    ): LazyCollection<Tk, Tv> {
        $retrieve = $this->valueRetriever($key);
        return $this->filter(($item, $_) ==> $retrieve($item) is nonnull);
    }

    public function whereIn(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
        bool $strict = false,
    ): LazyCollection<Tk, Tv> {
        $values = vec($values);
        return $this->filter(
            ($item, $_) ==> self::inValues($key($item), $values, $strict),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whereInStrict(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
    ): LazyCollection<Tk, Tv> {
        return $this->whereIn($key, $values, true);
    }

    public function whereNotIn(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
        bool $strict = false,
    ): LazyCollection<Tk, Tv> {
        $values = vec($values);
        return $this->reject(
            ($item, $_) ==> self::inValues($key($item), $values, $strict),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whereNotInStrict(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
    ): LazyCollection<Tk, Tv> {
        return $this->whereNotIn($key, $values, true);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    // The first and last of $values are the bounds, as in Laravel.
    public function whereBetween(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
    ): LazyCollection<Tk, Tv> {
        $values = vec($values);
        return $this->where($key, C\first($values), '>=')
            ->where($key, C\last($values), '<=');
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whereNotBetween(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
    ): LazyCollection<Tk, Tv> {
        $values = vec($values);
        $low = C\first($values);
        $high = C\last($values);
        return $this->filter(($item, $_) ==> {
            $value = $key($item);
            return self::spaceship($value, $low) < 0 ||
                self::spaceship($value, $high) > 0;
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whereInstanceOf(
        /* HAKANA_IGNORE[UnusedParameter] Hakana misses the is_a() use in the callback. */
        string $type,
    ): LazyCollection<Tk, Tv> {
        return $this->filter(($item, $_) ==> \is_a($item, $type));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function except(Traversable<Tk> $keys): LazyCollection<Tk, Tv> {
        return self::passthru(() ==> $this->collect()->except($keys));
    }

    // Stops enumerating once every key has been found.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function only(Traversable<Tk> $keys): LazyCollection<Tk, Tv> {
        $keys = keyset($keys);
        return new LazyCollection(() ==> {
            $remaining = $keys;
            foreach ($this->getIterator() as $key => $value) {
                if (C\contains_key($remaining, $key)) {
                    yield $key => $value;
                    unset($remaining[$key]);
                    if (C\is_empty($remaining)) break;
                }
            }
        });
    }

    // The listed keys of each item, for collections of rows.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function select(
        Traversable<arraykey> $keys,
    ): LazyCollection<Tk, dict<arraykey, mixed>> {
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
        ?(function(Tv, Tk): mixed) $key = null,
        bool $strict = false,
    ): LazyCollection<Tk, Tv> {
        return new LazyCollection(() ==> {
            $exists = vec[];
            foreach ($this->getIterator() as $entryKey => $value) {
                $id = $key is null ? $value : $key($value, $entryKey);
                if (self::inValues($id, $exists, $strict)) continue;
                $exists[] = $id;
                yield $entryKey => $value;
            }
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function uniqueStrict(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(Tv, Tk): mixed) $key = null,
    ): LazyCollection<Tk, Tv> {
        return $this->unique($key, true);
    }

    public function duplicates(
        ?(function(Tv): mixed) $callback = null,
        bool $strict = false,
    ): LazyCollection<Tk, mixed> {
        return self::passthru(
            () ==> $this->collect()->duplicates($callback, $strict),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function duplicatesStrict(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(Tv): mixed) $callback = null,
    ): LazyCollection<Tk, mixed> {
        return $this->duplicates($callback, true);
    }

    // Set operations, through an eager Collection as in Laravel.

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function diff(Traversable<Tv> $items): LazyCollection<Tk, Tv> {
        return self::passthru(() ==> $this->collect()->diff($items));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function diffUsing(
        Traversable<Tv> $items,
        (function(Tv, Tv): int) $callback,
    ): LazyCollection<Tk, Tv> {
        return self::passthru(
            () ==> $this->collect()->diffUsing($items, $callback),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function diffAssoc(
        KeyedContainer<Tk, Tv> $items,
    ): LazyCollection<Tk, Tv> {
        return self::passthru(() ==> $this->collect()->diffAssoc($items));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function diffAssocUsing(
        KeyedContainer<Tk, Tv> $items,
        (function(Tk, Tk): int) $callback,
    ): LazyCollection<Tk, Tv> {
        return self::passthru(
            () ==> $this->collect()->diffAssocUsing($items, $callback),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function diffKeys(
        KeyedContainer<Tk, mixed> $items,
    ): LazyCollection<Tk, Tv> {
        return self::passthru(() ==> $this->collect()->diffKeys($items));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function diffKeysUsing(
        KeyedContainer<Tk, mixed> $items,
        (function(Tk, Tk): int) $callback,
    ): LazyCollection<Tk, Tv> {
        return self::passthru(
            () ==> $this->collect()->diffKeysUsing($items, $callback),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function intersect(Traversable<Tv> $items): LazyCollection<Tk, Tv> {
        return self::passthru(() ==> $this->collect()->intersect($items));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function intersectUsing(
        Traversable<Tv> $items,
        (function(Tv, Tv): int) $callback,
    ): LazyCollection<Tk, Tv> {
        return self::passthru(
            () ==> $this->collect()->intersectUsing($items, $callback),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function intersectAssoc(
        KeyedContainer<Tk, Tv> $items,
    ): LazyCollection<Tk, Tv> {
        return self::passthru(() ==> $this->collect()->intersectAssoc($items));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function intersectAssocUsing(
        KeyedContainer<Tk, Tv> $items,
        (function(Tk, Tk): int) $callback,
    ): LazyCollection<Tk, Tv> {
        return self::passthru(
            () ==> $this->collect()->intersectAssocUsing($items, $callback),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function intersectByKeys(
        KeyedContainer<Tk, mixed> $items,
    ): LazyCollection<Tk, Tv> {
        return self::passthru(() ==> $this->collect()->intersectByKeys($items));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function merge(
        KeyedTraversable<Tk, Tv> $items,
    ): LazyCollection<arraykey, Tv> {
        return self::passthru(() ==> $this->collect()->merge($items));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function mergeRecursive(
        KeyedTraversable<arraykey, mixed> $items,
    ): LazyCollection<arraykey, mixed> {
        return self::passthru(() ==> $this->collect()->mergeRecursive($items));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function union(
        KeyedTraversable<Tk, Tv> $items,
    ): LazyCollection<Tk, Tv> {
        return self::passthru(() ==> $this->collect()->union($items));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function replace(
        KeyedTraversable<Tk, Tv> $items,
    ): LazyCollection<Tk, Tv> {
        return new LazyCollection(() ==> {
            $remaining = dict($items);
            foreach ($this->getIterator() as $key => $value) {
                if (C\contains_key($remaining, $key)) {
                    yield $key => $remaining[$key];
                    unset($remaining[$key]);
                } else {
                    yield $key => $value;
                }
            }
            foreach ($remaining as $key => $value)
                yield $key => $value;
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function replaceRecursive(
        KeyedTraversable<arraykey, mixed> $items,
    ): LazyCollection<arraykey, mixed> {
        return
            self::passthru(() ==> $this->collect()->replaceRecursive($items));
    }

    // The items as keys for the values, both enumerated together.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function combine<T>(
        Traversable<T> $values,
    ): LazyCollection<arraykey, T> {
        return new LazyCollection(() ==> {
            $message =
                'Both parameters should have an equal number of elements';
            $iterator = self::valuesOf($values);
            $started = false;
            foreach ($this->getIterator() as $key) {
                if (!$started) {
                    $iterator->next();
                    $started = true;
                }
                invariant($iterator->valid(), '%s', $message);
                yield ($key as arraykey) => $iterator->current();
                $iterator->next();
            }
            if (!$started) $iterator->next();
            invariant(!$iterator->valid(), '%s', $message);
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function crossJoin(
        Traversable<Tv> ...$lists
    ): LazyCollection<int, vec<Tv>> {
        return self::passthru(() ==> $this->collect()->crossJoin(...$lists));
    }

    // Rows of the items at each position, until every list runs out;
    // shorter lists give null.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function zip(
        Traversable<mixed> ...$items
    ): LazyCollection<int, vec<mixed>> {
        return new LazyCollection((): \Generator<int, vec<mixed>, void> ==> {
            $iterators = vec[$this->getIterator()];
            foreach ($items as $list)
                $iterators[] = self::valuesOf($list);
            foreach ($iterators as $iterator)
                $iterator->next();
            while (C\any($iterators, $iterator ==> $iterator->valid())) {
                yield Vec\map(
                    $iterators,
                    $iterator ==>
                        $iterator->valid() ? $iterator->current() : null,
                );
                foreach ($iterators as $iterator) {
                    if ($iterator->valid()) $iterator->next();
                }
            }
        });
    }

    // The items followed by the source's, renumbered.
    public function concat(Traversable<Tv> $source): LazyCollection<int, Tv> {
        return new LazyCollection((): \Generator<int, Tv, void> ==> {
            $index = 0;
            foreach ($this->getIterator() as $value) {
                yield $index => $value;
                $index++;
            }
            foreach ($source as $value) {
                yield $index => $value;
                $index++;
            }
        });
    }

    // Shape

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function collapse(): LazyCollection<int, mixed> {
        return new LazyCollection((): \Generator<int, mixed, void> ==> {
            foreach ($this->getIterator() as $item) {
                $values = self::enumerable($item);
                if ($values is null) continue;
                foreach ($values as $value)
                    yield $value;
            }
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function collapseWithKeys(): LazyCollection<arraykey, mixed> {
        return new LazyCollection(() ==> {
            foreach ($this->getIterator() as $item) {
                $values = self::enumerable($item);
                if ($values is null) continue;
                foreach ($values as $key => $value)
                    yield $key => $value;
            }
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function flatten(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?int $depth = null,
    ): LazyCollection<int, mixed> {
        return new LazyCollection(
            () ==> self::flattenItems($this->getIterator(), $depth),
        );
    }

    // Values that aren't array keys are skipped.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function flip(): LazyCollection<arraykey, Tk> {
        return new LazyCollection(() ==> {
            foreach ($this->getIterator() as $key => $value) {
                if ($value is arraykey) yield $value => $key;
            }
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function reverse(): LazyCollection<Tk, Tv> {
        return self::passthru(() ==> $this->collect()->reverse());
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function shuffle(): LazyCollection<int, Tv> {
        return self::passthru(() ==> $this->collect()->shuffle());
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function random(): Tv {
        return $this->collect()->random();
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function pad(int $size, Tv $value): LazyCollection<int, Tv> {
        if ($size < 0)
            return self::passthru(() ==> $this->collect()->pad($size, $value));
        return new LazyCollection((): \Generator<int, Tv, void> ==> {
            $yielded = 0;
            foreach ($this->getIterator() as $item) {
                yield $yielded => $item;
                $yielded++;
            }
            for (; $yielded < $size; $yielded++)
                yield $yielded => $value;
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function multiply(int $multiplier): LazyCollection<int, Tv> {
        return self::passthru(() ==> $this->collect()->multiply($multiplier));
    }

    // Keys with dots for nested containers.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dot(): LazyCollection<string, mixed> {
        return self::passthru(() ==> $this->collect()->dot());
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function undot(): LazyCollection<arraykey, mixed> {
        return self::passthru(() ==> $this->collect()->undot());
    }

    // Slicing

    // Negative offsets and lengths count from the end, which needs every
    // item, so they go through an eager Collection.
    public function slice(
        int $offset,
        ?int $length = null,
    ): LazyCollection<Tk, Tv> {
        if ($offset < 0 || ($length is nonnull && $length < 0))
            return self::passthru(
                () ==> $this->collect()->slice($offset, $length),
            );
        $instance = $this->skip($offset);
        return $length is null ? $instance : $instance->take($length);
    }

    public function skip(int $count): LazyCollection<Tk, Tv> {
        return new LazyCollection(() ==> {
            $iterator = $this->startedIterator();
            for (
                $skipped = 0;
                $skipped < $count && $iterator->valid();
                $skipped++
            )
                $iterator->next();
            while ($iterator->valid()) {
                yield $iterator->key() => $iterator->current();
                $iterator->next();
            }
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function skipUntil(
        (function(Tv, Tk): bool) $value,
    ): LazyCollection<Tk, Tv> {
        return $this->skipWhile($this->negate($value));
    }

    public function skipWhile(
        (function(Tv, Tk): bool) $value,
    ): LazyCollection<Tk, Tv> {
        return new LazyCollection(() ==> {
            $iterator = $this->startedIterator();
            while (
                $iterator->valid() &&
                $value($iterator->current(), $iterator->key())
            )
                $iterator->next();
            while ($iterator->valid()) {
                yield $iterator->key() => $iterator->current();
                $iterator->next();
            }
        });
    }

    // The first $limit items, or with a negative limit the last ones. A
    // positive limit stops enumerating at the last item taken.
    public function take(int $limit): LazyCollection<Tk, Tv> {
        if ($limit < 0) {
            $limit = Math\abs($limit);
            return new LazyCollection(() ==> {
                $ringBuffer = dict[];
                $position = 0;
                foreach ($this->getIterator() as $key => $value) {
                    $ringBuffer[$position] = tuple($key, $value);
                    $position = ($position + 1) % $limit;
                }
                $count = C\count($ringBuffer);
                for ($i = 0; $i < Math\minva($limit, $count); $i++) {
                    $pointer = $count < $limit ? $i : ($position + $i) % $limit;
                    list($key, $value) = $ringBuffer[$pointer];
                    yield $key => $value;
                }
            });
        }
        return new LazyCollection(() ==> {
            if ($limit === 0) return;
            $iterator = $this->startedIterator();
            for ($remaining = $limit; $remaining > 0; $remaining--) {
                if (!$iterator->valid()) break;
                yield $iterator->key() => $iterator->current();
                if ($remaining > 1) $iterator->next();
            }
        });
    }

    public function takeUntil(
        (function(Tv, Tk): bool) $value,
    ): LazyCollection<Tk, Tv> {
        return new LazyCollection(() ==> {
            foreach ($this->getIterator() as $key => $entryValue) {
                if ($value($entryValue, $key)) break;
                yield $key => $entryValue;
            }
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function takeWhile(
        (function(Tv, Tk): bool) $value,
    ): LazyCollection<Tk, Tv> {
        return $this->takeUntil($this->negate($value));
    }

    // Items until the timeout passes, checked after each item by the
    // second. The callback gets the last item and its key, or nulls when
    // the timeout had already passed.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function takeUntilTimeout(
        \DateTimeInterface $timeout,
        ?(function(?Tv, ?Tk): mixed) $callback = null,
    ): LazyCollection<Tk, Tv> {
        $timestamp = $timeout->getTimestamp();
        return new LazyCollection(() ==> {
            if ($this->now() >= $timestamp) {
                if ($callback is nonnull) $callback(null, null);
                return;
            }
            foreach ($this->getIterator() as $key => $value) {
                yield $key => $value;
                if ($this->now() >= $timestamp) {
                    if ($callback is nonnull) $callback($value, $key);
                    break;
                }
            }
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function nth(
        int $step,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        int $offset = 0,
    ): LazyCollection<int, Tv> {
        if ($step < 1)
            throw
                new \InvalidArgumentException('Step value must be at least 1.');
        return new LazyCollection((): \Generator<int, Tv, void> ==> {
            $position = 0;
            foreach ($this->slice($offset)->getIterator() as $item) {
                if ($position % $step === 0) yield $item;
                $position++;
            }
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function forPage(int $page, int $perPage): LazyCollection<Tk, Tv> {
        return $this->slice(Math\maxva(0, ($page - 1) * $perPage), $perPage);
    }

    public function chunk(
        int $size,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $preserveKeys = true,
    ): LazyCollection<int, LazyCollection<arraykey, Tv>> {
        if ($size <= 0) return LazyCollection::empty();
        return new LazyCollection(
            (): \Generator<int, LazyCollection<arraykey, Tv>, void> ==> {
                $iterator = $this->startedIterator();
                while ($iterator->valid()) {
                    $chunk = dict[];
                    while (true) {
                        if ($preserveKeys) {
                            $chunk[$iterator->key()] = $iterator->current();
                        } else {
                            $chunk[C\count($chunk)] = $iterator->current();
                        }
                        if (C\count($chunk) >= $size) break;
                        $iterator->next();
                        if (!$iterator->valid()) break;
                    }
                    yield LazyCollection::make($chunk);
                    $iterator->next();
                }
            },
        );
    }

    // Consecutive runs for which the callback holds against the current
    // chunk, which is a Collection as in Laravel.
    public function chunkWhile(
        (function(
            Tv,
            Tk,
            \Illuminate\Support\Collection<Tk, Tv>,
        ): bool) $callback,
    ): LazyCollection<int, LazyCollection<Tk, Tv>> {
        return new LazyCollection((): \Generator<
            int,
            LazyCollection<Tk, Tv>,
            void,
        > ==> {
            $iterator = $this->startedIterator();
            $chunk = \Illuminate\Support\Collection::empty<Tk, Tv>();
            if ($iterator->valid()) {
                $chunk->put($iterator->key(), $iterator->current());
                $iterator->next();
            }
            while ($iterator->valid()) {
                if (
                    !$callback($iterator->current(), $iterator->key(), $chunk)
                ) {
                    yield LazyCollection::make($chunk->all());
                    $chunk = \Illuminate\Support\Collection::empty<Tk, Tv>();
                }
                $chunk->put($iterator->key(), $iterator->current());
                $iterator->next();
            }
            if ($chunk->isNotEmpty()) yield LazyCollection::make($chunk->all());
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function chunkBy(
        (function(Tv, Tk): mixed) $key,
    ): LazyCollection<int, LazyCollection<Tk, Tv>> {
        return $this->chunkWhile(($value, $entryKey, $chunk) ==> {
            $items = $chunk->all();
            $lastKey = C\last_keyx($items);
            return self::loose(
                $key($value, $entryKey),
                $key($items[$lastKey], $lastKey),
            );
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function sliding(
        int $size = 2,
        int $step = 1,
    ): LazyCollection<int, LazyCollection<Tk, Tv>> {
        if ($size < 1)
            throw
                new \InvalidArgumentException('Size value must be at least 1.');
        if ($step < 1)
            throw
                new \InvalidArgumentException('Step value must be at least 1.');
        return new LazyCollection((): \Generator<
            int,
            LazyCollection<Tk, Tv>,
            void,
        > ==> {
            $iterator = $this->startedIterator();
            $chunk = dict[];
            while ($iterator->valid()) {
                $chunk[$iterator->key()] = $iterator->current();
                if (C\count($chunk) === $size) {
                    $window = LazyCollection::make($chunk);
                    $chunk = Dict\drop($chunk, $step);
                    yield $window;
                    // A step bigger than the window skips the items between
                    // windows.
                    for ($i = 0; $i < $step - $size && $iterator->valid(); $i++)
                        $iterator->next();
                }
                $iterator->next();
            }
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function split(
        int $numberOfGroups,
    ): LazyCollection<int, \Illuminate\Support\Collection<int, Tv>> {
        if ($numberOfGroups < 1)
            throw new \InvalidArgumentException(
                'Number of groups must be at least 1.',
            );
        return self::passthru(() ==> $this->collect()->split($numberOfGroups));
    }

    // Counts the items first, as Laravel does.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function splitIn(
        int $numberOfGroups,
    ): LazyCollection<int, LazyCollection<arraykey, Tv>> {
        if ($numberOfGroups < 1)
            throw new \InvalidArgumentException(
                'Number of groups must be at least 1.',
            );
        return $this->chunk((int)Math\ceil($this->count() / $numberOfGroups));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function partition(
        (function(Tv, Tk): bool) $key,
    ): LazyCollection<int, LazyCollection<Tk, Tv>> {
        $passed = dict[];
        $failed = dict[];
        foreach ($this->getIterator() as $entryKey => $value) {
            if ($key($value, $entryKey)) {
                $passed[$entryKey] = $value;
            } else {
                $failed[$entryKey] = $value;
            }
        }
        return LazyCollection::make(
            vec[LazyCollection::make($passed), LazyCollection::make($failed)],
        );
    }

    // Mapping

    public function map<T>(
        (function(Tv, Tk): T) $callback,
    ): LazyCollection<Tk, T> {
        return new LazyCollection(() ==> {
            foreach ($this->getIterator() as $key => $value)
                yield $key => $callback($value, $key);
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function mapWithKeys<Tk2 as arraykey, T>(
        (function(Tv, Tk): KeyedContainer<Tk2, T>) $callback,
    ): LazyCollection<Tk2, T> {
        return new LazyCollection(() ==> {
            foreach ($this->getIterator() as $key => $value) {
                foreach ($callback($value, $key) as $newKey => $newValue)
                    yield $newKey => $newValue;
            }
        });
    }

    public function mapToDictionary<Tk2 as arraykey, T>(
        (function(Tv, Tk): (Tk2, T)) $callback,
    ): LazyCollection<Tk2, vec<T>> {
        return
            self::passthru(() ==> $this->collect()->mapToDictionary($callback));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function mapToGroups<Tk2 as arraykey, T>(
        (function(Tv, Tk): (Tk2, T)) $callback,
    ): LazyCollection<Tk2, LazyCollection<int, T>> {
        $groups = $this->mapToDictionary($callback);
        return new LazyCollection(
            (): \Generator<Tk2, LazyCollection<int, T>, void> ==> {
                foreach ($groups->getIterator() as $group => $items)
                    yield $group => LazyCollection::make($items);
            },
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    // Laravel's mapInto(class): a factory, such as a constructor call,
    // builds each item from the value and key.
    public function mapInto<T>(
        (function(Tv, Tk): T) $class,
    ): LazyCollection<Tk, T> {
        return $this->map($class);
    }

    public function mapSpread<T>(
        (function(mixed...): T) $callback,
    ): LazyCollection<Tk, T> {
        return $this->map(($item, $key) ==> {
            $arguments = $item is Traversable<_> ? vec($item) : vec[$item];
            $arguments[] = $key;
            return $callback(...$arguments);
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function flatMap<T>(
        (function(Tv, Tk): Traversable<T>) $callback,
    ): LazyCollection<int, T> {
        return new LazyCollection((): \Generator<int, T, void> ==> {
            foreach ($this->getIterator() as $key => $item) {
                foreach ($callback($item, $key) as $value)
                    yield $value;
            }
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function pluck<T>(
        (function(Tv): T) $value,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(Tv): arraykey) $key = null,
    ): LazyCollection<arraykey, T> {
        return new LazyCollection(() ==> {
            $index = 0;
            foreach ($this->getIterator() as $item) {
                if ($key is null) {
                    yield $index => $value($item);
                    $index++;
                } else {
                    yield $key($item) => $value($item);
                }
            }
        });
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function keyBy(
        (function(Tv, Tk): arraykey) $keyBy,
    ): LazyCollection<arraykey, Tv> {
        return new LazyCollection(() ==> {
            foreach ($this->getIterator() as $key => $value)
                yield $keyBy($value, $key) => $value;
        });
    }

    // The groups are Collections, as Laravel groups through one.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function groupBy(
        (function(Tv, Tk): arraykey) $groupBy,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $preserveKeys = false,
    ): LazyCollection<arraykey, \Illuminate\Support\Collection<arraykey, Tv>> {
        return self::passthru(
            () ==> $this->collect()->groupBy($groupBy, $preserveKeys),
        );
    }

    // Iteration

    // Calls the callback for each item as it is enumerated.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function tapEach(
        (function(Tv, Tk): mixed) $callback,
    ): LazyCollection<Tk, Tv> {
        return new LazyCollection(() ==> {
            foreach ($this->getIterator() as $key => $value) {
                $callback($value, $key);
                yield $key => $value;
            }
        });
    }

    // Waits so that each item takes at least $seconds to enumerate.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function throttle(float $seconds): LazyCollection<Tk, Tv> {
        return new LazyCollection(() ==> {
            $microseconds = $seconds * 1000000;
            foreach ($this->getIterator() as $key => $value) {
                $fetchedAt = $this->preciseNow();
                yield $key => $value;
                $this->usleep(
                    (int)($microseconds - ($this->preciseNow() - $fetchedAt)),
                );
            }
        });
    }

    // Calls the callback, between items, each time $seconds have passed.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withHeartbeat(
        int $interval,
        (function(): mixed) $callback,
    ): LazyCollection<Tk, Tv> {
        return new LazyCollection(() ==> {
            $start = $this->now();
            foreach ($this->getIterator() as $key => $value) {
                $now = $this->now();
                if ($now - $start >= $interval) {
                    $callback();
                    $start = $now;
                }
                yield $key => $value;
            }
        });
    }

    // Ordering, through an eager Collection as in Laravel.

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function sort(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(Tv, Tv): int) $callback = null,
    ): LazyCollection<Tk, Tv> {
        return self::passthru(() ==> $this->collect()->sort($callback));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function sortDesc(): LazyCollection<Tk, Tv> {
        return self::passthru(() ==> $this->collect()->sortDesc());
    }

    public function sortBy(
        (function(Tv, Tk): mixed) $callback,
        bool $descending = false,
    ): LazyCollection<Tk, Tv> {
        return self::passthru(
            () ==> $this->collect()->sortBy($callback, $descending),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function sortByDesc(
        (function(Tv, Tk): mixed) $callback,
    ): LazyCollection<Tk, Tv> {
        return $this->sortBy($callback, true);
    }

    public function sortKeys(bool $descending = false): LazyCollection<Tk, Tv> {
        return self::passthru(() ==> $this->collect()->sortKeys($descending));
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function sortKeysDesc(): LazyCollection<Tk, Tv> {
        return $this->sortKeys(true);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function sortKeysUsing(
        (function(Tk, Tk): int) $callback,
    ): LazyCollection<Tk, Tv> {
        return
            self::passthru(() ==> $this->collect()->sortKeysUsing($callback));
    }

    // Output

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function implode(
        string $glue,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(Tv, Tk): mixed) $value = null,
    ): string {
        return $this->collect()->implode($glue, $value);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function join(string $glue, string $finalGlue = ''): string {
        return $this->collect()->join($glue, $finalGlue);
    }

    // Helpers

    // The length of the interval in whole seconds, from now.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function intervalSeconds(\DateInterval $interval): int {
        $start = new \DateTimeImmutable();
        return $start->add($interval)->getTimestamp() - $start->getTimestamp();
    }

    // The current Unix time in seconds.
    protected function now(): int {
        return \time();
    }

    // The current Unix time in microseconds.
    protected function preciseNow(): float {
        return (float)\microtime(true) * 1000000;
    }

    protected function usleep(int $microseconds): void {
        if ($microseconds > 0) \usleep($microseconds);
    }

    // An iterator moved onto the first item, for stepping by hand.
    private function startedIterator(): \Generator<Tk, Tv, void> {
        $iterator = $this->getIterator();
        $iterator->next();
        return $iterator;
    }

    // Laravel's passthru: the eager Collection method's result, computed
    // when the collection is enumerated.
    protected static function passthru<Tk2 as arraykey, Tv2>(
        (function(): \Illuminate\Support\Collection<Tk2, Tv2>) $method,
    ): LazyCollection<Tk2, Tv2> {
        return new LazyCollection(() ==> $method()->all());
    }

    private static function valuesOf<T>(
        Traversable<T> $items,
    ): \Generator<int, T, void> {
        foreach ($items as $item)
            yield $item;
    }

    // The entries of a container, Collection or LazyCollection, or null
    // for other values.
    private static function enumerable(
        mixed $value,
    ): ?KeyedTraversable<arraykey, mixed> {
        if ($value is LazyCollection<_, _>) return $value->getIterator();
        if ($value is \Illuminate\Support\Collection<_, _>)
            return $value->all();
        if ($value is KeyedContainer<_, _>) return $value;
        return null;
    }

    private static function flattenItems(
        KeyedTraversable<arraykey, mixed> $items,
        ?int $depth,
    ): \Generator<int, mixed, void> {
        foreach ($items as $item) {
            $nested = self::enumerable($item);
            if ($nested is null) {
                yield $item;
            } else if ($depth === 1) {
                foreach ($nested as $value)
                    yield $value;
            } else {
                foreach (
                    self::flattenItems(
                        $nested,
                        $depth is null ? null : $depth - 1,
                    ) as $value
                )
                    yield $value;
            }
        }
    }
}
