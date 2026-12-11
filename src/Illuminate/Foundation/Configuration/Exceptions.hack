namespace Illuminate\Foundation\Configuration;

use type Illuminate\Foundation\Exceptions\{
    Handler,
    ReportableHandler,
    ResponseFinalizer,
};
use type Illuminate\Support\Traits\DataKeys;

/**
 * Laravel's exception configuration, which withExceptions() hands to the
 * application's callback. The callbacks are typed as the Handler takes
 * them: report() and reportable() name the exception type as a type
 * argument, and renderers take the request and the exception. throttle(),
 * dontRetry() and dontRetryWhen() are left out, as the handler has no
 * report throttling and the HTTP client retries are configured per
 * request.
 */
final class Exceptions {
    // Create a new exception handling configuration instance.
    public function __construct(public Handler $handler) {}

    // Register a reportable callback.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function report<<<__Enforceable>> reify T as \Throwable>(
        (function(T): mixed) $using,
    ): ReportableHandler<T> {
        return $this->handler->reportable<T>($using);
    }

    // Register a reportable callback.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function reportable<<<__Enforceable>> reify T as \Throwable>(
        (function(T): mixed) $reportUsing,
    ): ReportableHandler<T> {
        return $this->handler->reportable<T>($reportUsing);
    }

    // Register a renderable callback.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function render(\Hacklar\ErrorRenderer $using): this {
        $this->handler->renderable($using);
        return $this;
    }

    // Register a renderable callback.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function renderable(\Hacklar\ErrorRenderer $renderUsing): this {
        $this->handler->renderable($renderUsing);
        return $this;
    }

    // Register a callback to prepare the final, rendered exception response.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function respond(ResponseFinalizer $using): this {
        $this->handler->respondUsing($using);
        return $this;
    }

    // Register a new exception mapping; the callback returns its argument
    // for exceptions it leaves alone.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function map((function(\Throwable): \Throwable) $from): this {
        $this->handler->map($from);
        return $this;
    }

    // Set the log level for the given exception type.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function level(
        classname<\Throwable> $type,
        \Hacklar\LogLevel $level,
    ): this {
        $this->handler->level($type, $level);
        return $this;
    }

    // Register a closure that should be used to build exception context data.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function context(
        (function(\Throwable): dict<string, mixed>) $contextCallback,
    ): this {
        $this->handler->buildContextUsing($contextCallback);
        return $this;
    }

    // Specify the callback that should be used to throttle reportable
    // exceptions.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function throttle(
        (function(\Throwable): ?\Illuminate\Support\Lottery) $throttleUsing,
    ): this {
        $this->handler->throttleUsing($throttleUsing);
        return $this;
    }

    // Indicate that the given exception types should stop job retries.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function dontRetry(vec<classname<\Throwable>> $class): this {
        $this->handler->dontRetry($class);
        return $this;
    }

    // Register a callback to determine if an exception should stop job
    // retries.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function dontRetryWhen(
        (function(\Throwable): bool) $dontRetryWhen,
    ): this {
        $this->handler->dontRetryWhen($dontRetryWhen);
        return $this;
    }

    // Indicate that the given exception type should not be reported.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dontReport(vec<classname<\Throwable>> $class): this {
        $this->handler->dontReport($class);
        return $this;
    }

    // Register a callback to determine if an exception should not be reported.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dontReportWhen(
        (function(\Throwable): bool) $dontReportWhen,
    ): this {
        $this->handler->dontReportWhen($dontReportWhen);
        return $this;
    }

    // Do not report duplicate exceptions.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dontReportDuplicates(): this {
        $this->handler->dontReportDuplicates();
        return $this;
    }

    // Indicate that the given attributes should never be flashed to the session on validation errors.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dontFlash(DataKeys $attributes): this {
        $this->handler->dontFlash($attributes);
        return $this;
    }

    // Register the callable that determines if the exception handler response should be JSON.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function shouldRenderJsonWhen(
        (function(\Illuminate\Http\Request, \Throwable): bool) $callback,
    ): this {
        $this->handler->shouldRenderJsonWhen($callback);
        return $this;
    }

    // Indicate that the given exception class should be reported even if it is ignored by default.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function stopIgnoring(vec<classname<\Throwable>> $class): this {
        foreach ($class as $exception)
            $this->handler->stopIgnoring($exception);
        return $this;
    }

    // Truncate request exception messages to the specified length.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function truncateRequestExceptionsAt(int $length): this {
        \Illuminate\Http\Client\RequestException::truncateAt($length);
        return $this;
    }

    // Disable request exception truncation.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function dontTruncateRequestExceptions(): this {
        \Illuminate\Http\Client\RequestException::dontTruncate();
        return $this;
    }
}
