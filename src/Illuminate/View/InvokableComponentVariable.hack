namespace Illuminate\View;

use type Illuminate\Support\Collection;

/**
 * Laravel's InvokableComponentVariable: a component method exposed to its
 * view, called when the view uses it. Hack cannot call an object or
 * forward property reads and method calls (__get, __call), so call
 * invoke() (Laravel's __invoke()) and use the result. getIterator() iterates the values.
 */
final class InvokableComponentVariable
    implements
        \Illuminate\Contracts\Support\DeferringDisplayableValue,
        \IteratorAggregate<mixed>,
        \StringishObject {
    // Create a new variable instance.
    public function __construct(private (function(): mixed) $callable) {}

    // Resolve the displayable value that the class is deferring.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolveDisplayableValue(): mixed {
        return $this->invoke();
    }

    // Get an iterator instance for the variable.
    public function getIterator(): \ArrayIterator<mixed> {
        $result = $this->invoke();
        if ($result is Collection<_, _>) $result = $result->all();
        return new \ArrayIterator(
            $result is KeyedContainer<_, _> ? $result : dict[],
        );
    }

    // Resolve the variable: Laravel's __invoke(), which Hack cannot call.
    public function invoke(): mixed {
        return ($this->callable)();
    }

    // Resolve the variable as a string.
    public function __toString(): string {
        return \HackCompat\View\string_value($this->invoke());
    }
}
