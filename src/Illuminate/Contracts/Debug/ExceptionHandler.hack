namespace Illuminate\Contracts\Debug;

/**
 * Laravel's ExceptionHandler contract, implemented by
 * Illuminate\Foundation\Exceptions\Handler. report() takes the current
 * request, which Laravel resolves from the container, and returns the HTTP
 * status the error's response will carry; render() is asynchronous and
 * renderForConsole() writes to the Hack console's OutputStyle.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract; applications may implement it. */
interface ExceptionHandler {
    // Report or log an exception.
    public function report(
        \Illuminate\Http\Request $request,
        \Throwable $e,
    ): int;

    // Determine if the exception should be reported.
    public function shouldReport(\Throwable $e): bool;

    // Render an exception into an HTTP response.
    public function render(
        \Illuminate\Http\Request $request,
        \Throwable $e,
    ): Awaitable<\Illuminate\Http\Response>;

    // Determine if the exception should be reported (Laravel's @method).
    public function isReporting(\Throwable $e): bool;

    // Build the log context for the exception (Laravel's @method).
    public function buildContextForException(
        \Throwable $e,
    ): dict<string, mixed>;

    // Determine if a queued job should stop retrying after the exception
    // (Laravel's @method).
    public function shouldStopRetries(\Throwable $e): bool;

    // Render an exception to the console.
    public function renderForConsole(
        \Illuminate\Console\OutputStyle $output,
        \Throwable $e,
    ): Awaitable<void>;
}
