namespace HackCompat\Container;

/**
 * The container entry of a generic service. The container keys services by
 * class name and checks what it returns with `as`, so it can bind
 * Dispatcher<mixed> but not resolve it: an erased type argument is not
 * enforceable. A non-generic subclass (HackCompat\Support\Facades\
 * EventBinding extends TypedBinding<Dispatcher<mixed>>) is enforceable and
 * has its own key, so a provider binds it next to the service, and code
 * that needs the full type, such as the generated facades, resolves it.
 */
abstract class TypedBinding<T> {
    public function __construct(public T $value) {}
}
