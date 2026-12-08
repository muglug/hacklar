namespace HackCompat\Support;

/**
 * A value boxed with its type as a reified type argument, which `as` and
 * `is` check even when the type has erased type arguments of its own
 * (Dispatcher<mixed>). Illuminate\Support\Facades\Facade keeps the
 * services and fakes it resolved in these boxes, and
 * Illuminate\Support\Once its memoized results.
 */
final class ResolvedInstance<reify T> {
    public function __construct(public T $value) {}
}
