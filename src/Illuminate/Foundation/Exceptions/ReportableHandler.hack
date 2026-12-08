namespace Illuminate\Foundation\Exceptions;

/**
 * Laravel's reportable callback for one exception type. Laravel reads the
 * type from the closure's first parameter through reflection; here it is
 * the reified type argument: $handler->reportable<MyError>($e ==> ...).
 * Returning false from the callback, or calling stop(), keeps the handler
 * from also logging the exception.
 */
final class ReportableHandler<<<__Enforceable>> reify T as \Throwable> {
    // Indicates if reporting should stop after invoking this handler.
    protected bool $shouldStop = false;

    // Create a new reportable handler instance.
    public function __construct(protected (function(T): mixed) $callback) {}

    // Invoke the handler; false when reporting should stop. Laravel's
    // __invoke: Hack cannot call an object.
    public function invoke(\Throwable $e): bool {
        $result = ($this->callback)($e as T);

        if ($result === false) return false;

        return !$this->shouldStop;
    }

    // Determine if the callback handles the given exception.
    public function handles(\Throwable $e): bool {
        return $e is T;
    }

    // Indicate that report handling should stop after invoking this callback.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function stop(): this {
        $this->shouldStop = true;
        return $this;
    }
}
