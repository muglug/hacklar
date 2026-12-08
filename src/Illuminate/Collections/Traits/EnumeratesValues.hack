namespace Illuminate\Support\Traits;

use namespace HH\Lib\{C, Dict, Math, Str, Vec};

// Laravel's EnumeratesValues, shared by Collection and LazyCollection.
// The methods that only read the items live here, over getIterator(),
// which both classes return keyed (Laravel's foreach over $this).
//
// The methods that build a collection are abstract here and declared on
// each class: Hack has no static<TKey, TNewValue>, so each class narrows
// the return type to its own collection type, and the trait states the
// element type through IteratorAggregate. Collection's methods return a
// base Collection rather than static, so subclasses keep their own
// constructors.
//
// Methods that take a key name in PHP take an accessor callback here, and
// mapInto and pipeInto take a factory rather than a class name, as Hack
// does not construct classes from strings. Laravel's __get higher-order
// proxies (proxy()) and getCachingIterator (HHVM has no CachingIterator)
// are left out.
trait EnumeratesValues<Tk as arraykey, Tv> {
    require implements \Countable;

    use Conditionable;

    protected bool $escapeWhenCastingToString = false;

    // The items, keyed, enumerated afresh for each call.
    abstract public function getIterator(): \HH\KeyedIterator<Tk, Tv>;

    // Constructors

    abstract public static function make<Tk2 as arraykey, Tv2>(
        KeyedTraversable<Tk2, Tv2> $items = dict[],
    ): \IteratorAggregate<Tv2>;

    abstract public static function wrap(
        mixed $value,
    ): \IteratorAggregate<mixed>;

    // The items of a Collection or LazyCollection; other values are
    // returned unchanged.
    public static function unwrap(mixed $value): mixed {
        if ($value is \Illuminate\Support\Collection<_, _>)
            return $value->all();
        if ($value is \Illuminate\Support\LazyCollection<_, _>)
            return $value->all();
        return $value;
    }

    abstract public static function empty(): \IteratorAggregate<mixed>;

    abstract public static function times<T>(
        int $number,
        (function(int): T) $callback,
    ): \IteratorAggregate<T>;

    abstract public static function fromJson(
        string $json,
        int $depth = 512,
        int $flags = 0,
    ): \IteratorAggregate<mixed>;

    // Aggregates

    public function sum(?(function(Tv): ?num) $callback = null): num {
        $total = 0;
        foreach ($this->numbers($callback) as $number)
            $total += $number;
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

    // The percentage of items that pass the callback, or null when empty.
    public function percentage(
        (function(Tv, Tk): bool) $callback,
        int $precision = 2,
    ): ?float {
        $total = 0;
        $passed = 0;
        foreach ($this->getIterator() as $key => $value) {
            $total++;
            if ($callback($value, $key)) $passed++;
        }
        if ($total === 0) return null;
        return Math\round($passed / $total * 100, $precision);
    }

    // Lookup

    // The first item matching Laravel's where operator.
    public function firstWhere(
        (function(Tv): mixed) $key,
        mixed $value = true,
        string $operator = '=',
    ): ?Tv {
        $matches = $this->operatorForWhere($key, $operator, $value);
        foreach ($this->getIterator() as $item) {
            if ($matches($item, null)) return $item;
        }
        return null;
    }

    // Whether more than one item (passing the callback) is present.
    public function hasMany(?(function(Tv, Tk): bool) $key = null): bool {
        $count = 0;
        foreach ($this->getIterator() as $entryKey => $value) {
            if ($key is null || $key($value, $entryKey)) {
                $count++;
                if ($count > 1) return true;
            }
        }
        return false;
    }

    public function isNotEmpty(): bool {
        foreach ($this->getIterator() as $_) {
            return true;
        }
        return false;
    }

    // The accessor's result for the first item.
    public function value<T>((function(Tv): T) $key, ?T $default = null): ?T {
        foreach ($this->getIterator() as $item) {
            return $key($item);
        }
        return $default;
    }

    public function some((function(Tv, Tk): bool) $key): bool {
        foreach ($this->getIterator() as $entryKey => $value) {
            if ($key($value, $entryKey)) return true;
        }
        return false;
    }

    public function every((function(Tv, Tk): bool) $key): bool {
        foreach ($this->getIterator() as $entryKey => $value) {
            if (!$key($value, $entryKey)) return false;
        }
        return true;
    }

    // Filtering, declared on each class.

    // Without a callback, rejects the truthy items.
    abstract public function reject(
        ?(function(Tv, Tk): bool) $callback = null,
    ): \IteratorAggregate<Tv>;

    abstract public function where(
        (function(Tv): mixed) $key,
        mixed $value = true,
        string $operator = '=',
    ): \IteratorAggregate<Tv>;

    abstract public function whereStrict(
        (function(Tv): mixed) $key,
        mixed $value,
    ): \IteratorAggregate<Tv>;

    abstract public function whereNull(
        ?(function(Tv): mixed) $key = null,
    ): \IteratorAggregate<Tv>;

    abstract public function whereNotNull(
        ?(function(Tv): mixed) $key = null,
    ): \IteratorAggregate<Tv>;

    abstract public function whereIn(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
        bool $strict = false,
    ): \IteratorAggregate<Tv>;

    abstract public function whereInStrict(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
    ): \IteratorAggregate<Tv>;

    abstract public function whereNotIn(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
        bool $strict = false,
    ): \IteratorAggregate<Tv>;

    abstract public function whereNotInStrict(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
    ): \IteratorAggregate<Tv>;

    // The first and last of $values are the bounds, as in Laravel.
    abstract public function whereBetween(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
    ): \IteratorAggregate<Tv>;

    abstract public function whereNotBetween(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
    ): \IteratorAggregate<Tv>;

    abstract public function whereInstanceOf(
        string $type,
    ): \IteratorAggregate<Tv>;

    abstract public function unique(
        ?(function(Tv, Tk): mixed) $key = null,
        bool $strict = false,
    ): \IteratorAggregate<Tv>;

    abstract public function uniqueStrict(
        ?(function(Tv, Tk): mixed) $key = null,
    ): \IteratorAggregate<Tv>;

    abstract public function forPage(
        int $page,
        int $perPage,
    ): \IteratorAggregate<Tv>;

    abstract public function partition(
        (function(Tv, Tk): bool) $key,
    ): \IteratorAggregate<\IteratorAggregate<Tv>>;

    abstract public function chunkBy(
        (function(Tv, Tk): mixed) $key,
    ): \IteratorAggregate<\IteratorAggregate<Tv>>;

    // Mapping, declared on each class.

    abstract public function mapSpread<T>(
        (function(mixed...): T) $callback,
    ): \IteratorAggregate<T>;

    abstract public function mapToGroups<Tk2 as arraykey, T>(
        (function(Tv, Tk): (Tk2, T)) $callback,
    ): \IteratorAggregate<\IteratorAggregate<T>>;

    abstract public function flatMap<T>(
        (function(Tv, Tk): Traversable<T>) $callback,
    ): \IteratorAggregate<T>;

    // Laravel's mapInto(class): a factory, such as a constructor call,
    // builds each item from the value and key.
    abstract public function mapInto<T>(
        (function(Tv, Tk): T) $class,
    ): \IteratorAggregate<T>;

    // Iteration

    // Stops when the callback returns false.
    public function each((function(Tv, Tk): mixed) $callback): this {
        foreach ($this->getIterator() as $key => $value) {
            if ($callback($value, $key) === false) break;
        }
        return $this;
    }

    public function eachSpread((function(mixed...): mixed) $callback): this {
        foreach ($this->getIterator() as $key => $item) {
            $arguments = $item is Traversable<_> ? vec($item) : vec[$item];
            $arguments[] = $key;
            if ($callback(...$arguments) === false) break;
        }
        return $this;
    }

    // Throws unless every item has one of the types: a get_debug_type name
    // or a class name.
    public function ensure(Traversable<string> $type): this {
        $types = vec($type);
        $position = 0;
        foreach ($this->getIterator() as $item) {
            $actual = self::debugType($item);
            if (
                !C\any(
                    $types,
                    $allowed ==> $allowed === $actual || \is_a($item, $allowed),
                )
            )
                throw new \UnexpectedValueException(Str\format(
                    "Collection should only include [%s] items, but '%s' found at position %d.",
                    Str\join($types, ', '),
                    $actual,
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
        foreach ($this->getIterator() as $key => $value)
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
        foreach ($this->getIterator() as $key => $value)
            $callback($initial, $value, $key);
        return $initial;
    }

    public function reduceSpread(
        (function(mixed...): vec<mixed>) $callback,
        mixed ...$initial
    ): vec<mixed> {
        $carry = vec($initial);
        foreach ($this->getIterator() as $key => $value) {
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

    // Laravel's pipeInto(class): a factory, such as a constructor call,
    // receives the collection.
    public function pipeInto<T>((function(this): T) $class): T {
        return $class($this);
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
            !$this->isNotEmpty(),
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

    // Output

    // An eager Collection of the items.
    public function collect(): \Illuminate\Support\Collection<Tk, Tv> {
        return new \Illuminate\Support\Collection($this->enumeratedItems());
    }

    public function toArray(): dict<Tk, mixed> {
        return Dict\map(
            $this->enumeratedItems(),
            $value ==> self::arrayable($value),
        );
    }

    // A JSON list when the keys run 0..n-1, as PHP encodes a list array.
    // JsonSerializable, Jsonable and Arrayable items are converted as in
    // Laravel.
    public function jsonSerialize(): mixed {
        $values = Dict\map(
            $this->enumeratedItems(),
            $value ==> {
                if ($value is \JsonSerializable) return $value->jsonSerialize();
                if ($value is \Illuminate\Contracts\Support\Jsonable)
                    return \json_decode($value->toJson(), true);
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

    // Writes the items and any extra values to standard output, as
    // Laravel's dump() does through VarDumper.
    public function dump(mixed ...$args): this {
        \var_dump($this->enumeratedItems());
        foreach ($args as $arg)
            \var_dump($arg);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Exits the process, so tests cannot call it. */
    public function dd(mixed ...$args): noreturn {
        $this->dump(...$args);
        exit(1);
    }

    // Helpers

    // Laravel's getArrayableItems: the items of a collection, container,
    // Arrayable, Jsonable or JsonSerializable value; null gives no items
    // and any other value is the only item.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getArrayableItems(mixed $items): dict<arraykey, mixed> {
        if ($items is null) return dict[];
        if ($items is \Illuminate\Support\Collection<_, _>)
            return dict($items->all());
        if ($items is \Illuminate\Support\LazyCollection<_, _>)
            return dict($items->all());
        if ($items is KeyedContainer<_, _>) return dict($items);
        if ($items is \Illuminate\Contracts\Support\Arrayable<_, _>)
            return dict($items->toArray());
        if ($items is KeyedTraversable<_, _>) {
            $result = dict[];
            foreach ($items as $key => $value) {
                /* HAKANA_IGNORE[RedundantTypeComparison] hh types the keys as mixed. */
                $result[$key as arraykey] = $value;
            }
            return $result;
        }
        if ($items is \Illuminate\Contracts\Support\Jsonable) {
            $decoded = \json_decode($items->toJson(), true);
            return $decoded is KeyedContainer<_, _> ? dict($decoded) : dict[];
        }
        if ($items is \JsonSerializable) {
            $serialized = $items->jsonSerialize();
            return $serialized is KeyedContainer<_, _>
                ? dict($serialized)
                : dict[0 => $serialized];
        }
        return dict[0 => $items];
    }

    // Laravel's useAsCallable: a callable that is not a function name.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function useAsCallable(mixed $value): bool {
        return !($value is string) && \is_callable($value);
    }

    // Laravel's valueRetriever: the accessor, or the item itself when
    // there is none. PHP also accepts a data_get key path.
    protected function valueRetriever(?(function(Tv): mixed) $value): (function(
        Tv,
    ): mixed) {
        return $value ?? ($item ==> $item);
    }

    private function enumeratedItems(): dict<Tk, Tv> {
        return dict($this->getIterator());
    }

    private function numbers(?(function(Tv): ?num) $callback): vec<num> {
        $numbers = vec[];
        foreach ($this->getIterator() as $value) {
            $number =
                $callback is null ? self::number($value) : $callback($value);
            if ($number is nonnull) $numbers[] = $number;
        }
        return $numbers;
    }

    // Laravel's operatorForWhere over an accessor.
    protected function operatorForWhere<T>(
        (function(T): mixed) $key,
        string $operator,
        mixed $value = null,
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

    // A callback returning its argument.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function identity<T>(): (function(T): T) {
        return $value ==> $value;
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

    // PHP's loose == for scalars, with Stringable objects compared as
    // their strings; other containers and objects compare strictly.
    private static function loose(mixed $a, mixed $b): bool {
        if ($a === $b) return true;
        if ($a is \StringishObject && !($b is \StringishObject))
            return self::loose($a->__toString(), $b);
        if ($b is \StringishObject && !($a is \StringishObject))
            return self::loose($a, $b->__toString());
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

    // PHP's <=>. As in PHP 8, an object is greater than a scalar, and a
    // Stringable object compares as its string.
    private static function spaceship(mixed $a, mixed $b): int {
        if ($a is \StringishObject && !($b is \StringishObject))
            return self::spaceship($a->__toString(), $b);
        if ($b is \StringishObject && !($a is \StringishObject))
            return self::spaceship($a, $b->__toString());
        if ($a is num && $b is num) return $a < $b ? -1 : ($a > $b ? 1 : 0);
        if ($a is null && $b is null) return 0;
        if ($a is null) return -1;
        if ($b is null) return 1;
        if ($a is bool && $b is bool) return (int)$a - (int)$b;
        if (\is_object($a) && !\is_object($b)) return 1;
        if (\is_object($b) && !\is_object($a)) return -1;
        if (self::number($a) is nonnull && self::number($b) is nonnull)
            return self::spaceship(self::number($a), self::number($b));
        return Str\compare(self::stringOf($a), self::stringOf($b)) <=> 0;
    }

    private static function number(mixed $value): ?num {
        if ($value is num) return $value;
        if ($value is string && \is_numeric($value)) return (float)$value;
        return null;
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
}
