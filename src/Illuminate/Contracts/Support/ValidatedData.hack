namespace Illuminate\Contracts\Support;

/**
 * Laravel's contract for validated input: arrayable, iterable and with
 * array access. Hack objects have no array access, so the offset methods
 * are declared and called directly.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's validated data contract. */
interface ValidatedData
    extends Arrayable<arraykey, mixed>, \IteratorAggregate<mixed> {
    public function offsetExists(arraykey $key): bool;
    public function offsetGet(arraykey $key): mixed;
    public function offsetSet(?arraykey $key, mixed $value): void;
    public function offsetUnset(arraykey $key): void;
}
