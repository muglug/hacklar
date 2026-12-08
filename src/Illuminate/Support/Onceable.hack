namespace Illuminate\Support;

/**
 * Laravel's Onceable: a callback memoized by Once under a hash, per object.
 *
 * Laravel builds one from the backtrace in its once() helper, hashing the
 * calling file, line and function with the closure's used variables, which
 * it reads by reflection. Hack has neither, so tryFromTrace() and the
 * once() helper are left out: the caller names the hash, the object the
 * result belongs to (null for a static or global call), and the objects
 * the callback uses, whose identity must match for the result to be reused.
 */
final class Onceable<T> {
    public function __construct(
        public string $hash,
        public ?nonnull $object,
        public (function(): T) $callable,
        private vec<nonnull> $objects = vec[],
    ) {}

    // The objects the callback uses.
    public function objects(): vec<nonnull> {
        return $this->objects;
    }
}
