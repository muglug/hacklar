namespace Illuminate\Support;

// Laravel's Enumerable: the methods Collection and LazyCollection share.
// Hack checks the implementations against these signatures, so a method
// is here only where both classes take the same parameters; each returns
// its own collection class, which Hack accepts as a covariant return.
interface Enumerable<Tk as arraykey, Tv>
    extends
        \Illuminate\Contracts\Support\Arrayable<Tk, mixed>,
        \IteratorAggregate<Tv>,
        \Countable,
        \JsonSerializable,
        \Illuminate\Contracts\Support\CanBeEscapedWhenCastToString {
    public static function make<Tk2 as arraykey, Tv2>(
        KeyedTraversable<Tk2, Tv2> $items = dict[],
    ): Enumerable<Tk2, Tv2>;
    public static function times<T>(
        int $number,
        (function(int): T) $callback,
    ): Enumerable<int, T>;
    public static function range(
        int $from,
        int $to,
        int $step = 1,
    ): Enumerable<int, int>;
    public static function wrap(mixed $value): Enumerable<arraykey, mixed>;
    public static function unwrap(mixed $value): mixed;
    public static function empty<Tk2 as arraykey, Tv2>(): Enumerable<Tk2, Tv2>;
    public function all(): dict<Tk, Tv>;
    public function when(
        mixed $value = null,
        ?(function(this, mixed): mixed) $callback = null,
        ?(function(this, mixed): mixed) $default = null,
    ): this;
    public function unless(
        mixed $value = null,
        ?(function(this, mixed): mixed) $callback = null,
        ?(function(this, mixed): mixed) $default = null,
    ): this;
    public function average(?(function(Tv): ?num) $callback = null): ?num;
    public function median(?(function(Tv): ?num) $key = null): ?num;
    public function mode(
        ?(function(Tv): ?arraykey) $key = null,
    ): ?vec<arraykey>;
    public function collapse(): Enumerable<int, mixed>;
    public function some((function(Tv, Tk): bool) $key): bool;
    public function containsStrict(mixed $key): bool;
    public function avg(?(function(Tv): ?num) $callback = null): ?num;
    public function contains(mixed $key): bool;
    public function doesntContain(mixed $key): bool;
    public function crossJoin(
        Traversable<Tv> ...$lists
    ): Enumerable<int, vec<Tv>>;
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dd(mixed ...$args): noreturn;
    public function dump(mixed ...$args): this;
    public function diff(Traversable<Tv> $items): Enumerable<Tk, Tv>;
    public function diffUsing(
        Traversable<Tv> $items,
        (function(Tv, Tv): int) $callback,
    ): Enumerable<Tk, Tv>;
    public function diffAssoc(
        KeyedContainer<Tk, Tv> $items,
    ): Enumerable<Tk, Tv>;
    public function diffAssocUsing(
        KeyedContainer<Tk, Tv> $items,
        (function(Tk, Tk): int) $callback,
    ): Enumerable<Tk, Tv>;
    public function diffKeys(
        KeyedContainer<Tk, mixed> $items,
    ): Enumerable<Tk, Tv>;
    public function diffKeysUsing(
        KeyedContainer<Tk, mixed> $items,
        (function(Tk, Tk): int) $callback,
    ): Enumerable<Tk, Tv>;
    public function duplicates(
        ?(function(Tv): mixed) $callback = null,
        bool $strict = false,
    ): Enumerable<Tk, mixed>;
    public function duplicatesStrict(
        ?(function(Tv): mixed) $callback = null,
    ): Enumerable<Tk, mixed>;
    public function each((function(Tv, Tk): mixed) $callback): this;
    public function eachSpread((function(mixed...): mixed) $callback): this;
    public function every((function(Tv, Tk): bool) $key): bool;
    public function except(Traversable<Tk> $keys): Enumerable<Tk, Tv>;
    public function filter(
        ?(function(Tv, Tk): bool) $callback = null,
    ): Enumerable<Tk, Tv>;
    public function whenEmpty(
        (function(this): mixed) $callback,
        ?(function(this): mixed) $default = null,
    ): this;
    public function whenNotEmpty(
        (function(this): mixed) $callback,
        ?(function(this): mixed) $default = null,
    ): this;
    public function unlessEmpty(
        (function(this): mixed) $callback,
        ?(function(this): mixed) $default = null,
    ): this;
    public function unlessNotEmpty(
        (function(this): mixed) $callback,
        ?(function(this): mixed) $default = null,
    ): this;
    public function where(
        (function(Tv): mixed) $key,
        mixed $value = true,
        string $operator = '=',
    ): Enumerable<Tk, Tv>;
    public function whereNull(
        ?(function(Tv): mixed) $key = null,
    ): Enumerable<Tk, Tv>;
    public function whereNotNull(
        ?(function(Tv): mixed) $key = null,
    ): Enumerable<Tk, Tv>;
    public function whereStrict(
        (function(Tv): mixed) $key,
        mixed $value,
    ): Enumerable<Tk, Tv>;
    public function whereIn(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
        bool $strict = false,
    ): Enumerable<Tk, Tv>;
    public function whereInStrict(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
    ): Enumerable<Tk, Tv>;
    public function whereBetween(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
    ): Enumerable<Tk, Tv>;
    public function whereNotBetween(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
    ): Enumerable<Tk, Tv>;
    public function whereNotIn(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
        bool $strict = false,
    ): Enumerable<Tk, Tv>;
    public function whereNotInStrict(
        (function(Tv): mixed) $key,
        Traversable<mixed> $values,
    ): Enumerable<Tk, Tv>;
    public function whereInstanceOf(string $type): Enumerable<Tk, Tv>;
    public function first(
        ?(function(Tv, Tk): bool) $callback = null,
        ?Tv $default = null,
    ): ?Tv;
    public function firstWhere(
        (function(Tv): mixed) $key,
        mixed $value = true,
        string $operator = '=',
    ): ?Tv;
    public function flatten(?int $depth = null): Enumerable<int, mixed>;
    public function flip(): Enumerable<arraykey, Tk>;
    public function get(Tk $key, ?Tv $default = null): ?Tv;
    public function groupBy(
        (function(Tv, Tk): arraykey) $groupBy,
        bool $preserveKeys = false,
    ): Enumerable<arraykey, \Illuminate\Support\Collection<arraykey, Tv>>;
    public function keyBy(
        (function(Tv, Tk): arraykey) $keyBy,
    ): Enumerable<arraykey, Tv>;
    public function has(Tk ...$key): bool;
    public function hasAny(Tk ...$key): bool;
    public function implode(
        string $glue,
        ?(function(Tv, Tk): mixed) $value = null,
    ): string;
    public function intersect(Traversable<Tv> $items): Enumerable<Tk, Tv>;
    public function intersectUsing(
        Traversable<Tv> $items,
        (function(Tv, Tv): int) $callback,
    ): Enumerable<Tk, Tv>;
    public function intersectAssoc(
        KeyedContainer<Tk, Tv> $items,
    ): Enumerable<Tk, Tv>;
    public function intersectAssocUsing(
        KeyedContainer<Tk, Tv> $items,
        (function(Tk, Tk): int) $callback,
    ): Enumerable<Tk, Tv>;
    public function intersectByKeys(
        KeyedContainer<Tk, mixed> $items,
    ): Enumerable<Tk, Tv>;
    public function isEmpty(): bool;
    public function isNotEmpty(): bool;
    public function containsOneItem(
        ?(function(Tv, Tk): bool) $callback = null,
    ): bool;
    public function containsManyItems(
        ?(function(Tv, Tk): bool) $callback = null,
    ): bool;
    public function hasSole(?(function(Tv, Tk): bool) $key = null): bool;
    public function hasMany(?(function(Tv, Tk): bool) $key = null): bool;
    public function join(string $glue, string $finalGlue = ''): string;
    public function keys(): Enumerable<int, Tk>;
    public function last(
        ?(function(Tv, Tk): bool) $callback = null,
        ?Tv $default = null,
    ): ?Tv;
    public function map<T>((function(Tv, Tk): T) $callback): Enumerable<Tk, T>;
    public function mapSpread<T>(
        (function(mixed...): T) $callback,
    ): Enumerable<Tk, T>;
    public function mapToDictionary<Tk2 as arraykey, T>(
        (function(Tv, Tk): (Tk2, T)) $callback,
    ): Enumerable<Tk2, vec<T>>;
    public function mapWithKeys<Tk2 as arraykey, T>(
        (function(Tv, Tk): KeyedContainer<Tk2, T>) $callback,
    ): Enumerable<Tk2, T>;
    public function flatMap<T>(
        (function(Tv, Tk): Traversable<T>) $callback,
    ): Enumerable<int, T>;
    public function mapInto<T>((function(Tv, Tk): T) $class): Enumerable<Tk, T>;
    public function merge(
        KeyedTraversable<Tk, Tv> $items,
    ): Enumerable<arraykey, Tv>;
    public function mergeRecursive(
        KeyedTraversable<arraykey, mixed> $items,
    ): Enumerable<arraykey, mixed>;
    public function combine<T>(Traversable<T> $values): Enumerable<arraykey, T>;
    public function union(KeyedTraversable<Tk, Tv> $items): Enumerable<Tk, Tv>;
    public function min(?(function(Tv): ?num) $callback = null): ?num;
    public function max(?(function(Tv): ?num) $callback = null): ?num;
    public function nth(int $step, int $offset = 0): Enumerable<int, Tv>;
    public function only(Traversable<Tk> $keys): Enumerable<Tk, Tv>;
    public function forPage(int $page, int $perPage): Enumerable<Tk, Tv>;
    public function random(): Tv;
    public function reduce<T>(
        (function(T, Tv, Tk): T) $callback,
        T $initial,
    ): T;
    public function reduceInto<T>(
        T $initial,
        (function(T, Tv, Tk): mixed) $callback,
    ): T;
    public function reduceSpread(
        (function(mixed...): vec<mixed>) $callback,
        mixed ...$initial
    ): vec<mixed>;
    public function replace(
        KeyedTraversable<Tk, Tv> $items,
    ): Enumerable<Tk, Tv>;
    public function replaceRecursive(
        KeyedTraversable<arraykey, mixed> $items,
    ): Enumerable<arraykey, mixed>;
    public function reverse(): Enumerable<Tk, Tv>;
    public function search(mixed $value, bool $strict = false): ?Tk;
    public function before(mixed $value, bool $strict = false): ?Tv;
    public function after(mixed $value, bool $strict = false): ?Tv;
    public function shuffle(): Enumerable<int, Tv>;
    public function skip(int $count): Enumerable<Tk, Tv>;
    public function skipUntil(
        (function(Tv, Tk): bool) $value,
    ): Enumerable<Tk, Tv>;
    public function skipWhile(
        (function(Tv, Tk): bool) $value,
    ): Enumerable<Tk, Tv>;
    public function slice(int $offset, ?int $length = null): Enumerable<Tk, Tv>;
    public function split(
        int $numberOfGroups,
    ): Enumerable<int, \Illuminate\Support\Collection<int, Tv>>;
    public function sole(?(function(Tv, Tk): bool) $key = null): Tv;
    public function firstOrFail(?(function(Tv, Tk): bool) $key = null): Tv;
    public function sort(
        ?(function(Tv, Tv): int) $callback = null,
    ): Enumerable<Tk, Tv>;
    public function sortDesc(): Enumerable<Tk, Tv>;
    public function sortBy(
        (function(Tv, Tk): mixed) $callback,
        bool $descending = false,
    ): Enumerable<Tk, Tv>;
    public function sortByDesc(
        (function(Tv, Tk): mixed) $callback,
    ): Enumerable<Tk, Tv>;
    public function sortKeys(bool $descending = false): Enumerable<Tk, Tv>;
    public function sortKeysDesc(): Enumerable<Tk, Tv>;
    public function sortKeysUsing(
        (function(Tk, Tk): int) $callback,
    ): Enumerable<Tk, Tv>;
    public function sum(?(function(Tv): ?num) $callback = null): num;
    public function take(int $limit): Enumerable<Tk, Tv>;
    public function takeUntil(
        (function(Tv, Tk): bool) $value,
    ): Enumerable<Tk, Tv>;
    public function takeWhile(
        (function(Tv, Tk): bool) $value,
    ): Enumerable<Tk, Tv>;
    public function tap((function(this): mixed) $callback): this;
    public function pipe<T>((function(this): T) $callback): T;
    public function pipeInto<T>((function(this): T) $class): T;
    public function pipeThrough(
        vec<(function(mixed): mixed)> $callbacks,
    ): mixed;
    public function pluck<T>(
        (function(Tv): T) $value,
        ?(function(Tv): arraykey) $key = null,
    ): Enumerable<arraykey, T>;
    public function reject(
        ?(function(Tv, Tk): bool) $callback = null,
    ): Enumerable<Tk, Tv>;
    public function undot(): Enumerable<arraykey, mixed>;
    public function unique(
        ?(function(Tv, Tk): mixed) $key = null,
        bool $strict = false,
    ): Enumerable<Tk, Tv>;
    public function uniqueStrict(
        ?(function(Tv, Tk): mixed) $key = null,
    ): Enumerable<Tk, Tv>;
    public function values(): Enumerable<int, Tv>;
    public function pad(int $size, Tv $value): Enumerable<int, Tv>;
    public function getIterator(): \HH\KeyedIterator<Tk, Tv>;
    public function count(): int;
    public function countBy(
        ?(function(Tv, Tk): arraykey) $countBy = null,
    ): Enumerable<arraykey, int>;
    public function zip(
        Traversable<mixed> ...$items
    ): Enumerable<int, vec<mixed>>;
    public function collect(): \Illuminate\Support\Collection<Tk, Tv>;
    public function toArray(): dict<Tk, mixed>;
    public function jsonSerialize(): mixed;
    public function toJson(int $options = 0): string;
    public function toPrettyJson(int $options = 0): string;
    public function __toString(): string;
    public function escapeWhenCastingToString(bool $escape = true): this;
}
