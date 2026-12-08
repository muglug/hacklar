namespace Illuminate\Container;

/**
 * A lazily evaluated list that can be iterated more than once: each
 * iteration calls the generator function again.
 *
 * Laravel's count may be an int or a callable. Hack has no union of the
 * two, so the count is always a function; it is called once, on the first
 * count(), and its result is kept.
 */
final class RewindableGenerator<+T>
    implements \IteratorAggregate<T>, \Countable {
    private ?int $resolvedCount = null;

    public function __construct(
        private (function(): Iterator<T>) $generator,
        private (function(): int) $count,
    ) {}

    public function getIterator(): Iterator<T> {
        return ($this->generator)();
    }

    public function count(): int {
        $count = $this->resolvedCount;
        if ($count is null) {
            $count = ($this->count)();
            $this->resolvedCount = $count;
        }
        return $count;
    }
}
