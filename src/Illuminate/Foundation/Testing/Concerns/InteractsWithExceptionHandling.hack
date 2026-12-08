namespace Illuminate\Foundation\Testing\Concerns;

use type Illuminate\Validation\ValidationException;

/**
 * Laravel's exception handling helpers for tests. Laravel swaps the
 * ExceptionHandler binding for an anonymous handler that rethrows; here
 * the application's handler is told to rethrow (Handler::withoutHandling).
 * assertThrows() is HackCompat\Testing\Assert's, which takes the expected
 * class first; assertDoesntThrow() is ported here.
 */
trait InteractsWithExceptionHandling {
    require extends \HackCompat\Testing\TestCase;

    // Provided by InteractsWithTestCaseLifecycle.
    abstract public function app(): \Illuminate\Foundation\Application;

    protected ?bool $originalExceptionHandling = null;

    protected function flushExceptionHandlingState(): void {
        $this->originalExceptionHandling = null;
    }

    // Restore exception handling.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected function withExceptionHandling(): this {
        if ($this->originalExceptionHandling is nonnull)
            $this->app()->errors->withHandling();
        return $this;
    }

    // Only handle the given exceptions via the exception handler.
    protected function handleExceptions(
        vec<classname<\Throwable>> $exceptions,
    ): this {
        return $this->withoutExceptionHandling($exceptions);
    }

    // Only handle validation exceptions via the exception handler.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function handleValidationExceptions(): this {
        return $this->handleExceptions(vec[ValidationException::class]);
    }

    // Disable exception handling for the test, except the given classes.
    protected function withoutExceptionHandling(
        vec<classname<\Throwable>> $except = vec[],
    ): this {
        $this->originalExceptionHandling ??=
            $this->app()->errors->handlesExceptions();
        $this->app()->errors->withoutHandling($except);
        return $this;
    }

    // Assert that the given callback does not throw an exception.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function assertDoesntThrow((function(): mixed) $test): this {
        $thrown = null;
        try {
            $test();
        } catch (\Throwable $exception) {
            $thrown = $exception;
        }
        static::assertFalse(
            $thrown is nonnull,
            'Unexpected exception of type '.
            ($thrown is nonnull ? \get_class($thrown) : '').
            ' with message '.
            ($thrown?->getMessage() ?? '').
            ' was thrown.',
        );
        return $this;
    }
}
