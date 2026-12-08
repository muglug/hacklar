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
    require class \Illuminate\Foundation\Testing\TestCase;

    protected ?bool $originalExceptionHandling = null;

    // Restore exception handling.
    protected function withExceptionHandling(): this {
        if ($this->originalExceptionHandling is nonnull)
            $this->app->errors->withHandling();
        return $this;
    }

    // Only handle the given exceptions via the exception handler.
    protected function handleExceptions(
        vec<classname<\Throwable>> $exceptions,
    ): this {
        return $this->withoutExceptionHandling($exceptions);
    }

    // Only handle validation exceptions via the exception handler.
    protected function handleValidationExceptions(): this {
        return $this->handleExceptions(vec[ValidationException::class]);
    }

    // Disable exception handling for the test, except the given classes.
    protected function withoutExceptionHandling(
        vec<classname<\Throwable>> $except = vec[],
    ): this {
        $this->originalExceptionHandling ??=
            $this->app->errors->handlesExceptions();
        $this->app->errors->withoutHandling($except);
        return $this;
    }

    // Assert that the given callback does not throw an exception.
    protected function assertDoesntThrow((function(): mixed) $test): this {
        $thrown = null;
        try {
            $test();
        } catch (\Throwable $exception) {
            $thrown = $exception;
        }
        static::assertFalse(
            $thrown is nonnull,
            \sprintf(
                'Unexpected exception of type %s with message %s was thrown.',
                $thrown is nonnull ? \get_class($thrown) : '',
                $thrown?->getMessage() ?? '',
            ),
        );
        return $this;
    }
}
