namespace Illuminate\Support\Testing\Fakes;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Foundation\Exceptions\Handler;
use type Illuminate\Http\{Request, Response};

// Picks reported exceptions in assertions: a class name, or a truth test.
case type ExpectedException = classname<\Throwable>
    | (function(\Throwable): bool);

/**
 * Laravel's exception handler fake. It wraps the application's Handler
 * (Laravel's ExceptionHandler contract has no Hack port, and the handler is
 * final) and records the exceptions it would report, of the given classes
 * or of every class. Exceptions it does not fake reach the handler. A
 * recorded report returns status 500, as the handler's report() returns
 * the response status. Laravel's assertReported() also takes a closure
 * typed by its parameter; here a truth test takes any Throwable. Calls
 * Laravel forwards to the handler with __call go through handler().
 * Failed assertions throw invariant violations.
 */
final class ExceptionHandlerFake implements Fake {
    protected vec<\Throwable> $reported = vec[];

    protected bool $throwOnReport = false;

    public function __construct(
        protected ?Handler $handler = null,
        protected vec<classname<\Throwable>> $exceptions = vec[],
    ) {}

    public function handler(): ?Handler {
        return $this->handler;
    }

    public function assertReported(ExpectedException $exception): void {
        invariant(
            $this->wasReported($exception),
            '%s',
            'The expected ['.
            self::describe($exception).
            '] exception was not reported.',
        );
    }

    public function assertReportedCount(int $count): void {
        $total = C\count($this->reported);
        invariant(
            $total === $count,
            '%s',
            'The total number of exceptions reported was '.
            $total.
            ' instead of '.
            $count.
            '.',
        );
    }

    public function assertNotReported(ExpectedException $exception): void {
        invariant(
            !$this->wasReported($exception),
            '%s',
            'The expected ['.
            self::describe($exception).
            '] exception was reported.',
        );
    }

    public function assertNothingReported(): void {
        invariant(
            C\is_empty($this->reported),
            '%s',
            'The following exceptions were reported: '.
            Str\join(Vec\map($this->reported, $e ==> \get_class($e)), ', ').
            '.',
        );
    }

    // Report or log an exception: faked ones are recorded.
    public function report(Request $request, \Throwable $error): int {
        if (!$this->isFakedException($error)) {
            return $this->requireHandler()->report($request, $error);
        }
        if (!$this->shouldReport($error)) return 500;
        $this->reported[] = $error;
        if ($this->throwOnReport) throw $error;
        return 500;
    }

    public function shouldReport(\Throwable $error): bool {
        return $this->runningWithoutExceptionHandling() ||
            ($this->handler?->shouldReport($error) ?? true);
    }

    public function render(
        Request $request,
        \Throwable $error,
    ): Awaitable<Response> {
        return $this->requireHandler()->render($request, $error);
    }

    // Render an exception to the console through the handler.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function renderForConsole(
        \Illuminate\Console\OutputStyle $output,
        \Throwable $e,
    ): Awaitable<void> {
        return $this->requireHandler()->renderForConsole($output, $e);
    }

    // Laravel forwards these to the handler through __call.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isReporting(\Throwable $e): bool {
        return $this->requireHandler()->isReporting($e);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function buildContextForException(
        \Throwable $e,
    ): dict<string, mixed> {
        return $this->requireHandler()->buildContextForException($e);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function shouldStopRetries(\Throwable $e): bool {
        return $this->requireHandler()->shouldStopRetries($e);
    }

    /**
     * Determine if the fake wraps a handler running without exception
     * handling. Laravel checks for its WithoutExceptionHandlingHandler;
     * the Hack handler records withoutHandling() instead.
     */
    protected function runningWithoutExceptionHandling(): bool {
        return !($this->handler?->handlesExceptions() ?? true);
    }

    // Throw exceptions when they are reported.
    public function throwOnReport(): this {
        $this->throwOnReport = true;
        return $this;
    }

    // Throw the first reported exception.
    public function throwFirstReported(): this {
        $first = C\first($this->reported);
        if ($first is nonnull) throw $first;
        return $this;
    }

    public function reported(): vec<\Throwable> {
        return $this->reported;
    }

    public function setHandler(Handler $handler): this {
        $this->handler = $handler;
        return $this;
    }

    protected function isFakedException(\Throwable $error): bool {
        return C\is_empty($this->exceptions) ||
            C\contains($this->exceptions, \get_class($error));
    }

    private function wasReported(ExpectedException $exception): bool {
        if ($exception is string)
            return C\any($this->reported, $e ==> \get_class($e) === $exception);
        return C\any($this->reported, $exception);
    }

    private function requireHandler(): Handler {
        $handler = $this->handler;
        if ($handler is null)
            throw new \LogicException(
                'The exception handler fake has no handler for unfaked exceptions.',
            );
        return $handler;
    }

    private static function describe(ExpectedException $exception): string {
        return $exception is string ? $exception : 'Closure';
    }
}
