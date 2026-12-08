namespace Illuminate\Database\Eloquent\Casts;

use namespace HH\Lib\C;

/**
 * Laravel's cast ArrayObject. PHP's ArrayObject has no Hack counterpart,
 * so this is a mutable keyed container with offset methods in place of
 * array access.
 */
final class ArrayObject<Tk as arraykey, Tv>
    implements
        \Illuminate\Contracts\Support\Arrayable<Tk, Tv>,
        \JsonSerializable,
        \IteratorAggregate<Tv>,
        \Countable {
    private dict<Tk, Tv> $storage;

    public function __construct(KeyedTraversable<Tk, Tv> $items = dict[]) {
        $this->storage = dict($items);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetExists(Tk $key): bool {
        return C\contains_key($this->storage, $key);
    }

    public function offsetGet(Tk $key): ?Tv {
        return $this->storage[$key] ?? null;
    }

    public function offsetSet(Tk $key, Tv $value): void {
        $this->storage[$key] = $value;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetUnset(Tk $key): void {
        unset($this->storage[$key]);
    }

    public function getArrayCopy()[]: dict<Tk, Tv> {
        return $this->storage;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function collect(): \Illuminate\Support\Collection<Tk, Tv> {
        return new \Illuminate\Support\Collection($this->storage);
    }

    public function toArray(): dict<Tk, Tv> {
        return $this->storage;
    }

    public function jsonSerialize(): mixed {
        return $this->storage;
    }

    public function getIterator(): Iterator<Tv> {
        foreach ($this->storage as $value)
            yield $value;
    }

    public function count(): int {
        return C\count($this->storage);
    }
}
