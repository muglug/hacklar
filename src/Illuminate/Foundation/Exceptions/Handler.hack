namespace Illuminate\Foundation\Exceptions;

use namespace HH\Lib\{C, Dict, Keyset, Str, Vec};
use type Facebook\XHP\HTML\{h1, main, p};
use type Illuminate\Auth\Access\AuthorizationException;
use type Illuminate\Database\Eloquent\ModelNotFoundException;
use type Illuminate\Database\RecordsNotFoundException;
use type Illuminate\Foundation\Precognition;
use type Illuminate\Http\Exceptions\{
    HttpResponseException,
    ThrottleRequestsException,
};
use type Illuminate\Support\Traits\DataKeys;
use type Illuminate\Validation\ValidationException;

// Rewrites a response just before it is returned.
type ResponseFinalizer = (function(
    \Illuminate\Http\Response,
    \Throwable,
    \Illuminate\Http\Request,
): \Illuminate\Http\Response);

/**
 * Reports and renders uncaught errors. Laravel's class-name lists take
 * class names here too, checked with is_a; its closure registrations take
 * typed callbacks.
 */
final class Handler implements \Illuminate\Contracts\Debug\ExceptionHandler {
    private vec<classname<\Throwable>> $dontReport = vec[];
    private vec<classname<\Throwable>> $internalDontReport = vec[
        \Hacklar\HttpError::class,
        HttpResponseException::class,
        AuthorizationException::class,
        \Illuminate\Auth\AuthenticationException::class,
        RecordsNotFoundException::class,
        ValidationException::class,
        ThrottleRequestsException::class,
        \Illuminate\Http\Exceptions\OriginMismatchException::class,
        \Illuminate\Session\TokenMismatchException::class,
    ];
    private vec<(function(\Throwable): bool)> $dontReportCallbacks = vec[];
    private vec<classname<\Throwable>> $dontRetry = vec[];
    private vec<(function(\Throwable): bool)> $dontRetryCallbacks = vec[];
    private vec<(function(\Throwable): ?\Illuminate\Support\Lottery)>
        $throttleCallbacks = vec[];
    private ?\Throwable $currentlyReporting = null;
    private dict<classname<\Throwable>, \Hacklar\LogLevel> $levels = dict[];
    private vec<(function(\Throwable): \Throwable)> $exceptionMap = vec[];
    private vec<(function(\Throwable): dict<string, mixed>)> $contextCallbacks =
        vec[];
    private bool $withoutDuplicates = false;
    // Holds each reported exception so its object hash is not reused while
    // the handler remembers it; Laravel uses a WeakMap.
    private dict<string, \Throwable> $reportedExceptionMap = dict[];
    private ?(function(\Illuminate\Http\Request, \Throwable): bool)
        $shouldRenderJsonWhenCallback = null;
    private ?ResponseFinalizer $finalizeResponseCallback = null;
    private vec<\Hacklar\ErrorRenderer> $renderers = vec[];
    private vec<\Hacklar\AsyncErrorRenderer> $asyncRenderers = vec[];
    private vec<\Hacklar\ErrorReporter> $reporters = vec[];
    // The reportable() callbacks: null when a callback does not handle the
    // exception, false when reporting should stop.
    private vec<(function(\Throwable): ?bool)> $reportCallbacks = vec[];
    private keyset<arraykey> $dontFlash =
        keyset['current_password', 'password', 'password_confirmation'];
    // Set by the testing withoutExceptionHandling(): the exception classes
    // still rendered; any other error is rethrown. Laravel swaps the
    // handler binding for an anonymous class instead.
    private ?vec<classname<\Throwable>> $rethrowExcept = null;
    private ?\Illuminate\Support\Testing\Fakes\ExceptionHandlerFake $fake =
        null;
    public function __construct(
        private bool $debug = false,
        private ?\Illuminate\Log\Logger $logger = null,
    ) {}

    // Rethrow errors rather than reporting and rendering them, except the
    // given classes, as Laravel's testing withoutExceptionHandling() does.
    public function withoutHandling(
        vec<classname<\Throwable>> $except = vec[],
    ): void {
        $this->rethrowExcept = $except;
    }

    // Report and render errors again.
    public function withHandling(): void {
        $this->rethrowExcept = null;
    }

    // Send reports to the given fake (Exceptions::fake()), or stop.
    public function setFake(
        ?\Illuminate\Support\Testing\Fakes\ExceptionHandlerFake $fake,
    ): void {
        $this->fake = $fake;
    }

    public function handlesExceptions(): bool {
        return $this->rethrowExcept is null;
    }

    private function rethrowUnlessHandled(
        \Illuminate\Http\Request $request,
        \Throwable $error,
    ): void {
        $except = $this->rethrowExcept;
        if ($except is null) return;
        if (
            \HH\Lib\C\any(
                $except,
                $class ==> \get_class($error) === $class ||
                    \is_subclass_of($error, $class),
            )
        ) return;
        if ($error is \Hacklar\HttpError && $error->status === 404)
            throw new \Hacklar\HttpError(
                404,
                $request->method().' '.$request->url(),
                $error->headers,
                $error,
            );
        throw $error;
    }
    public function renderUsing(\Hacklar\ErrorRenderer $render): void {
        $this->renderers[] = $render;
    }
    public function renderAsyncUsing(
        \Hacklar\AsyncErrorRenderer $render,
    ): void {
        $this->asyncRenderers[] = $render;
    }
    public function reportUsing(\Hacklar\ErrorReporter $report): void {
        $this->reporters[] = $report;
    }

    public function dontFlash(DataKeys $attributes): this {
        $this->dontFlash = Keyset\union(
            $this->dontFlash,
            $attributes is vec<_> ? $attributes : vec[$attributes],
        );
        return $this;
    }

    // Register a reportable callback for exceptions of type T, as
    // Laravel's reportable(); its type comes from the type argument where
    // Laravel reflects on the closure. A callback returning false, or a
    // stopped handler, keeps the exception from being logged.
    public function reportable<<<__Enforceable>> reify T as \Throwable>(
        (function(T): mixed) $reportUsing,
    ): ReportableHandler<T> {
        $handler = new ReportableHandler<T>($reportUsing);
        $this->reportCallbacks[] = (\Throwable $e): ?bool ==>
            $handler->handles($e) ? $handler->invoke($e) : null;
        return $handler;
    }

    public function renderable(\Hacklar\ErrorRenderer $renderUsing): this {
        $this->renderUsing($renderUsing);
        return $this;
    }

    // Errors of these classes (or subclasses) are not reported.
    public function dontReport(vec<classname<\Throwable>> $exceptions): this {
        foreach ($exceptions as $exception)
            $this->ignore($exception);
        return $this;
    }

    public function ignore(classname<\Throwable> $exceptions): this {
        if (!C\contains($this->dontReport, $exceptions))
            $this->dontReport[] = $exceptions;
        return $this;
    }

    // Reports errors of this class even when they are ignored by default.
    public function stopIgnoring(classname<\Throwable> $exceptions): this {
        $this->dontReport =
            Vec\filter($this->dontReport, $class ==> $class !== $exceptions);
        $this->internalDontReport = Vec\filter(
            $this->internalDontReport,
            $class ==> $class !== $exceptions,
        );
        return $this;
    }

    public function dontReportWhen(
        (function(\Throwable): bool) $dontReportWhen,
    ): this {
        $this->dontReportCallbacks[] = $dontReportWhen;
        return $this;
    }

    // Reports each error object once, however often it reaches the handler.
    public function dontReportDuplicates(): this {
        $this->withoutDuplicates = true;
        return $this;
    }

    // The log level for errors of this class.
    public function level(
        classname<\Throwable> $type,
        \Hacklar\LogLevel $level,
    ): this {
        $this->levels[$type] = $level;
        return $this;
    }

    // Replaces errors before they are reported or rendered; the callback
    // returns its argument for errors it leaves alone.
    public function map((function(\Throwable): \Throwable) $from): this {
        $this->exceptionMap[] = $from;
        return $this;
    }

    // Adds log context for reported errors.
    public function buildContextUsing(
        (function(\Throwable): dict<string, mixed>) $contextCallback,
    ): this {
        $this->contextCallbacks[] = $contextCallback;
        return $this;
    }

    // Decides when errors render as JSON instead of HTML.
    public function shouldRenderJsonWhen(
        (function(\Illuminate\Http\Request, \Throwable): bool) $callback,
    ): this {
        $this->shouldRenderJsonWhenCallback = $callback;
        return $this;
    }

    // Rewrites every rendered error response.
    public function respondUsing(ResponseFinalizer $callback): this {
        $this->finalizeResponseCallback = $callback;
        return $this;
    }

    public function shouldReport(\Throwable $e): bool {
        return !$this->shouldntReport($e);
    }

    protected function shouldntReport(\Throwable $e): bool {
        if (
            $this->withoutDuplicates &&
            C\contains_key(
                $this->reportedExceptionMap,
                (string)\spl_object_hash($e),
            )
        )
            return true;
        if ($e is \Illuminate\Contracts\Debug\ShouldntReport) return true;
        // Laravel ignores every HTTP exception unless stopIgnoring() removes
        // it; server errors still report here.
        foreach ($this->internalDontReport as $type)
            if (
                self::isA($e, $type) &&
                !(
                    $type === nameof \Hacklar\HttpError &&
                    $e is \Hacklar\HttpError &&
                    $e->status >= 500
                )
            )
                return true;
        foreach ($this->dontReport as $type)
            if (self::isA($e, $type)) return true;
        foreach ($this->dontReportCallbacks as $callback)
            if ($callback($e)) return true;
        try {
            $throttle = $this->throttle($e);
            return $throttle is nonnull && !$throttle->wins();
        } catch (\Throwable $_) {
            return false;
        }
    }

    protected function mapException(\Throwable $e): \Throwable {
        foreach ($this->exceptionMap as $map)
            $e = $map($e);
        return $e;
    }

    protected function mapLogLevel(\Throwable $e): \Hacklar\LogLevel {
        foreach ($this->levels as $type => $level)
            if (self::isA($e, $type)) return $level;
        return \Hacklar\LogLevel::ERROR;
    }

    public function buildContextForException(
        \Throwable $e,
    ): dict<string, mixed> {
        return $this->exceptionContext($e);
    }

    protected function exceptionContext(\Throwable $e): dict<string, mixed> {
        $context = dict[];
        foreach ($this->contextCallbacks as $callback)
            $context = Dict\merge($context, $callback($e));
        return $context;
    }

    // Context for every report: the signed-in principal, as Laravel adds
    // the authenticated user's ID.
    protected function context(
        \Illuminate\Http\Request $request,
    ): dict<string, mixed> {
        $principal = $request->principal;
        return $principal is null ? dict[] : dict['userId' => $principal];
    }

    protected function buildExceptionContext(
        \Illuminate\Http\Request $request,
        \Throwable $e,
    ): dict<string, mixed> {
        return Dict\merge(
            $this->buildContextForException($e),
            $this->context($request),
            dict[
                'exception' => \get_class($e),
                'message' => $e->getMessage(),
                'route' => $request->route()?->uri(),
            ],
        );
    }

    private static function isA(
        \Throwable $e,
        classname<\Throwable> $type,
    ): bool {
        return \get_class($e) === $type || \is_subclass_of($e, $type);
    }

    protected function isHttpException(\Throwable $e): bool {
        return $e is \Hacklar\HttpError || $e is ThrottleRequestsException;
    }

    protected function shouldReturnJson(
        \Illuminate\Http\Request $request,
        \Throwable $e,
    ): bool {
        $callback = $this->shouldRenderJsonWhenCallback;
        return $callback is nonnull
            ? $callback($request, $e)
            : $request->expectsJson();
    }

    // The JSON body of an error response.
    protected function convertExceptionToArray(
        \Throwable $e,
        int $status,
    ): dict<string, mixed> {
        $message = $e->getMessage();
        if ($status >= 500 && !$this->debug && !($e is ValidationException)) {
            $message = 'Server Error';
        } else if (
            $e is RecordsNotFoundException && !($e is ModelNotFoundException)
        ) {
            $message = 'Not found.';
        }
        $json = dict['message' => $message];
        if ($e is ValidationException) $json['errors'] = $e->errors();
        if ($this->debug && $status >= 500) $json['exception'] = \get_class($e);
        return $json;
    }

    protected function finalizeRenderedResponse(
        \Illuminate\Http\Request $request,
        \Illuminate\Http\Response $response,
        \Throwable $e,
    ): \Illuminate\Http\Response {
        $callback = $this->finalizeResponseCallback;
        return
            $callback is null ? $response : $callback($response, $e, $request);
    }

    public function render(
        \Illuminate\Http\Request $request,
        \Throwable $e,
    ): Awaitable<\Illuminate\Http\Response> {
        return $this->handleAsync($request, $e);
    }

    public function isDebugging(): bool {
        return $this->debug;
    }

    // Report an error and return the status its response will carry.
    // While Exceptions::fake() is active the fake receives every report,
    // as Laravel's fake replaces the ExceptionHandler binding.
    public function report(
        \Illuminate\Http\Request $request,
        \Throwable $e,
    ): int {
        $fake = $this->fake;
        if ($fake is nonnull) return $fake->report($request, $e);
        return $this->reportWithoutFake($request, $e);
    }

    // Report an error through this handler alone; the fake calls this for
    // the exceptions it does not fake.
    public function reportWithoutFake(
        \Illuminate\Http\Request $request,
        \Throwable $e,
    ): int {
        $e = $this->mapException($e);
        if (!$this->shouldntReport($e)) $this->reportThrowable($request, $e);
        return $this->statusFor($e);
    }

    // Runs the reportable() callbacks, then logs the error and calls the
    // reporters. Laravel also calls an exception's own report() method,
    // which Hack cannot look up without reflection.
    protected function reportThrowable(
        \Illuminate\Http\Request $request,
        \Throwable $e,
    ): void {
        if ($this->withoutDuplicates)
            $this->reportedExceptionMap[(string)\spl_object_hash($e)] = $e;
        foreach ($this->reportCallbacks as $callback)
            if ($callback($e) === false) return;
        $originallyReporting = $this->currentlyReporting;
        $this->currentlyReporting = $e;
        try {
            $this->newLogger($request)
                ?->log(
                    $this->mapLogLevel($e),
                    $e->getMessage(),
                    $this->buildExceptionContext($request, $e),
                );
            foreach ($this->reporters as $report)
                $report($request, $e);
        } finally {
            $this->currentlyReporting = $originallyReporting;
        }
    }

    // Whether the given error is being reported right now.
    public function isReporting(\Throwable $e): bool {
        return $this->currentlyReporting === $e;
    }

    // The request's logger, falling back to the handler's own; Laravel
    // resolves the PSR logger from the container.
    protected function newLogger(
        \Illuminate\Http\Request $request,
    ): ?\Illuminate\Log\Logger {
        return $request->logger ?? $this->logger;
    }

    // Laravel registers reportable and renderable callbacks here; Hack
    // applications configure the handler when the application is built.
    public function register(): void {}

    // Errors of these classes (or subclasses) stop queued job retries.
    public function dontRetry(vec<classname<\Throwable>> $exceptions): this {
        foreach ($exceptions as $exception)
            if (!C\contains($this->dontRetry, $exception))
                $this->dontRetry[] = $exception;
        return $this;
    }

    public function dontRetryWhen(
        (function(\Throwable): bool) $dontRetryWhen,
    ): this {
        $this->dontRetryCallbacks[] = $dontRetryWhen;
        return $this;
    }

    public function shouldStopRetries(\Throwable $e): bool {
        foreach ($this->dontRetry as $type)
            if (self::isA($e, $type)) return true;
        return C\any($this->dontRetryCallbacks, $callback ==> $callback($e));
    }

    // Samples reported errors: a callback returns a Lottery for the errors
    // it throttles and null for the rest, where Laravel reads the error
    // class from the closure's parameter type. Laravel's RateLimiter
    // limits are not offered: the rate limiter is asynchronous and the
    // handler decides synchronously.
    public function throttleUsing(
        (function(\Throwable): ?\Illuminate\Support\Lottery) $throttleUsing,
    ): this {
        $this->throttleCallbacks[] = $throttleUsing;
        return $this;
    }

    protected function throttle(\Throwable $e): ?\Illuminate\Support\Lottery {
        foreach ($this->throttleCallbacks as $callback) {
            $response = $callback($e);
            if ($response is nonnull) return $response;
        }
        return null;
    }

    public function contextForException(
        \Illuminate\Http\Request $request,
        \Throwable $e,
    ): dict<string, mixed> {
        return $this->buildExceptionContext($request, $e);
    }

    private function statusFor(\Throwable $e): int {
        if ($e is HttpResponseException) return $e->getResponse()->status;
        if ($e is AuthorizationException) return $e->status() ?? 403;
        if ($e is \Illuminate\Auth\AuthenticationException) return 401;
        if ($e is RecordsNotFoundException) return 404;
        if (
            $e is \Illuminate\Routing\Exceptions\BackedEnumCaseNotFoundException
        )
            return 404;
        if ($e is ValidationException)
            return $e->getResponse()?->status ?? $e->status;
        if ($e is ThrottleRequestsException) return $e->getStatusCode();
        if ($e is \Illuminate\Http\Exceptions\OriginMismatchException)
            return 403;
        if ($e is \Illuminate\Session\TokenMismatchException) return 419;
        return $e is \Hacklar\HttpError ? $e->status : 500;
    }

    // Turns framework errors into HTTP errors before default rendering.
    protected function prepareException(\Throwable $e): \Throwable {
        $previous = $e is \Exception ? $e : null;
        if ($e is ModelNotFoundException)
            return new \Hacklar\HttpError(
                404,
                $e->getMessage(),
                dict[],
                $previous,
            );
        if (
            $e is \Illuminate\Routing\Exceptions\BackedEnumCaseNotFoundException
        )
            return new \Hacklar\HttpError(
                404,
                $e->getMessage(),
                dict[],
                $previous,
            );
        // As in Laravel, a status given to the denial takes the response's
        // message, or else the status text.
        if ($e is AuthorizationException) {
            $status = $e->status();
            if ($status is null)
                return new \Hacklar\HttpError(
                    403,
                    $e->getMessage(),
                    dict[],
                    $previous,
                );
            $message = $e->response()?->message();
            return new \Hacklar\HttpError(
                $status,
                $message is nonnull && $message !== ''
                    ? $message
                    : (
                        \Hacklar\HttpStatusText::forStatus($status) ??
                        'Whoops, looks like something went wrong.'
                    ),
                dict[],
                $previous,
            );
        }
        if ($e is \Illuminate\Http\Exceptions\OriginMismatchException)
            return new \Hacklar\HttpError(
                403,
                $e->getMessage(),
                dict[],
                $previous,
            );
        if ($e is \Illuminate\Session\TokenMismatchException)
            return new \Hacklar\HttpError(
                419,
                $e->getMessage(),
                dict[],
                $previous,
            );
        if ($e is RecordsNotFoundException)
            return new \Hacklar\HttpError(404, 'Not found.', dict[], $previous);
        return $e;
    }

    // The renderUsing() callbacks; the first response wins.
    protected function renderViaCallbacks(
        \Illuminate\Http\Request $request,
        \Throwable $e,
    ): ?\Illuminate\Http\Response {
        foreach ($this->renderers as $render) {
            $response = $render($request, $e);
            if ($response is nonnull) return $response;
        }
        return null;
    }

    public function handle(
        \Illuminate\Http\Request $request,
        \Throwable $e,
    ): \Illuminate\Http\Response {
        $this->rethrowUnlessHandled($request, $e);
        $e = $this->mapException($e);
        $this->report($request, $e);
        $response = $this->renderViaCallbacks($request, $e);
        $response = $response is nonnull
            ? $this->finalizeRenderedResponse($request, $response, $e)
            : \HH\Asio\join($this->renderDefault($request, $e));
        return Precognition::prepareResponse($request, $response);
    }

    public async function handleAsync(
        \Illuminate\Http\Request $request,
        \Throwable $e,
    ): Awaitable<\Illuminate\Http\Response> {
        $this->rethrowUnlessHandled($request, $e);
        $e = $this->mapException($e);
        $this->report($request, $e);
        // As in Laravel, a Responsable exception renders itself.
        if ($e is \Illuminate\Contracts\Support\Responsable)
            return Precognition::prepareResponse(
                $request,
                $e->toResponse($request),
            );
        $response = $this->renderViaCallbacks($request, $e);
        if ($response is null)
            $response =
                await $this->renderExceptionWithCustomRenderer($request, $e);
        if ($response is null) {
            $response = await $this->renderDefault($request, $e);
        } else {
            $response =
                $this->finalizeRenderedResponse($request, $response, $e);
        }
        return Precognition::prepareResponse($request, $response);
    }

    // The renderAsyncUsing() renderers, given the response status; a
    // renderer that throws is logged and skipped. Laravel's version hands
    // the error to a registered ExceptionRenderer.
    protected async function renderExceptionWithCustomRenderer(
        \Illuminate\Http\Request $request,
        \Throwable $e,
    ): Awaitable<?\Illuminate\Http\Response> {
        $status = $this->statusFor($e);
        foreach ($this->asyncRenderers as $render) {
            try {
                $response = await $render($request, $e, $status);
                if ($response is nonnull) return $response;
            } catch (\Throwable $failure) {
                $this->newLogger($request)
                    ?->log(
                        \Hacklar\LogLevel::WARNING,
                        'Custom error renderer failed',
                        dict['exception' => \get_class($failure)],
                    );
            }
        }
        return null;
    }

    public async function renderValidationRedirect(
        \Illuminate\Http\Request $request,
        ValidationException $error,
    ): Awaitable<?\Illuminate\Http\Response> {
        if (
            $error->getResponse() is nonnull ||
            $error->redirectTo is null ||
            $request->expectsJson()
        ) return null;

        return await $this->handleAsync($request, $error);
    }

    private async function renderDefault(
        \Illuminate\Http\Request $request,
        \Throwable $e,
    ): Awaitable<\Illuminate\Http\Response> {
        if ($e is HttpResponseException) {
            $response = $e->getResponse();
        } else if ($e is \Illuminate\Auth\AuthenticationException) {
            $response = await $this->unauthenticated($request, $e);
        } else if ($e is ValidationException) {
            $response =
                $this->convertValidationExceptionToResponse($e, $request);
        } else {
            $response = await $this->renderExceptionResponse($request, $e);
        }
        return $this->finalizeRenderedResponse($request, $response, $e);
    }

    protected function renderExceptionResponse(
        \Illuminate\Http\Request $request,
        \Throwable $e,
    ): Awaitable<\Illuminate\Http\Response> {
        $e = $this->prepareException($e);
        if ($this->shouldReturnJson($request, $e))
            return async {
                return $this->prepareJsonResponse($request, $e);
            };
        return $this->prepareResponse($request, $e);
    }

    // Browsers go to the login page, remembering the intended URL; other
    // clients get the default 401 response. Laravel answers browsers
    // without a login route with an empty 401.
    protected async function unauthenticated(
        \Illuminate\Http\Request $request,
        \Illuminate\Auth\AuthenticationException $exception,
    ): Awaitable<\Illuminate\Http\Response> {
        $redirect = $exception->redirectTo($request);
        if (
            $redirect is nonnull &&
            !$this->shouldReturnJson($request, $exception) &&
            !$request->expectsJson()
        )
            return \Illuminate\Routing\UrlGenerator::localTarget(
                $request,
                $redirect,
            ) ===
                $redirect
                ? \Hacklar\BrowserAuth::redirect($request, $redirect, true)
                : new \Illuminate\Http\RedirectResponse($redirect, 302);
        return await $this->renderExceptionResponse($request, $exception);
    }

    // The exception's own response, a JSON error list, or a redirect back
    // (to the exception's target or the previous URL) with the errors
    // flashed.
    protected function convertValidationExceptionToResponse(
        ValidationException $e,
        \Illuminate\Http\Request $request,
    ): \Illuminate\Http\Response {
        $response = $e->getResponse();
        if ($response is nonnull) return $response;
        return $this->shouldReturnJson($request, $e)
            ? $this->invalidJson($request, $e)
            : $this->invalid($request, $e);
    }

    protected function invalid(
        \Illuminate\Http\Request $request,
        ValidationException $exception,
    ): \Illuminate\Http\Response {
        $response = new \Illuminate\Http\RedirectResponse(
            $exception->redirectTo ??
                \Illuminate\Routing\UrlGenerator::previous($request),
            302,
            dict[
                'Cache-Control' => 'no-store',
                'X-Content-Type-Options' => 'nosniff',
            ],
        );
        $session = $request->session;
        if ($session is nonnull) {
            $request->flashExcept(vec($this->dontFlash));
            $stored = $session->get('errors');
            $bags = $stored is dict<_, _> ? $stored : dict[];
            $bag = $request->input('_error_bag');
            $bags[$bag is string ? $bag : $exception->errorBag] =
                $exception->errors();
            $session->flash('errors', $bags);
        }
        return $response;
    }

    protected function invalidJson(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        \Illuminate\Http\Request $request,
        ValidationException $exception,
    ): \Illuminate\Http\JsonResponse {
        return $this->withErrorHeaders(
            $exception,
            \Illuminate\Http\Response::json(
                dict[
                    'message' => $exception->getMessage(),
                    'errors' => $exception->errors(),
                ],
                $exception->status,
            ),
        );
    }

    protected function prepareJsonResponse(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        \Illuminate\Http\Request $request,
        \Throwable $e,
    ): \Illuminate\Http\JsonResponse {
        $status = $this->statusFor($e);
        return $this->withErrorHeaders(
            $e,
            \Illuminate\Http\Response::json(
                $this->convertExceptionToArray($e, $status),
                $status,
            ),
        );
    }

    // The HTML error page. Laravel shows the debug renderer for non-HTTP
    // errors in debug mode; here debug mode shows the message on the page.
    protected function prepareResponse(
        \Illuminate\Http\Request $request,
        \Throwable $e,
    ): Awaitable<\Illuminate\Http\Response> {
        return $this->renderHttpException($request, $e);
    }

    // Renders the error page view, falling back to a plain page when the
    // view fails, as Laravel does. An application's "errors::<status>" or
    // "errors::<class>xx" view (see getHttpExceptionView()) renders with
    // the errors and the exception; without one, the built-in page does.
    protected async function renderHttpException(
        \Illuminate\Http\Request $request,
        \Throwable $e,
    ): Awaitable<\Illuminate\Http\Response> {
        $status = $this->statusFor($e);
        $message = (string)(
            $this->convertExceptionToArray($e, $status)['message'] ?? ''
        );
        try {
            $view = $this->getHttpExceptionView($e);
            if ($view is nonnull) {
                $views = self::viewFactory();
                invariant(
                    $views is nonnull,
                    'getHttpExceptionView() found a view',
                );
                $rendered = await $views->make($view, dict[
                    'errors' => new \Illuminate\Support\ViewErrorBag(),
                    'exception' => $e,
                ])
                    ->render();
                return $this->withErrorHeaders(
                    $e,
                    new \Illuminate\Http\Response(
                        $rendered,
                        $status,
                        dict['Content-Type' => 'text/html; charset=UTF-8'],
                    ),
                );
            }
            // The title carries the status text, as Laravel's error pages
            // do.
            $title = \Hacklar\HttpStatusText::forStatus($status) ??
                'Whoops, looks like something went wrong.';
            $response = await \Hacklar\View::page(
                new \Laravel\Head\Head($status.' | '.$title),
                <main><h1>{$status}</h1><p>{$message}</p></main>,
            );
            $response->status = $status;
        } catch (\Throwable $failure) {
            if ($this->debug) throw $failure;
            $this->report($request, $failure);
            $response = $this->convertExceptionToResponse($e);
        }
        return $this->withErrorHeaders($e, $response);
    }

    // Laravel's getHttpExceptionView(): the "errors::<status>" view, then
    // the "errors::<class>xx" view, when the application registered one.
    // Laravel finds them in the errors view namespace's paths; views here
    // are registered by name, so there are no error view paths to register.
    protected function getHttpExceptionView(\Throwable $e): ?string {
        $views = self::viewFactory();
        if ($views is null) return null;
        $view = 'errors::'.$this->statusFor($e);
        if ($views->exists($view)) return $view;
        $view = Str\slice($view, 0, Str\length($view) - 2).'xx';
        return $views->exists($view) ? $view : null;
    }

    private static function viewFactory(): ?\Illuminate\View\Factory {
        $container = \Illuminate\Container\Container::getInstance();
        return $container->bound<\Illuminate\View\Factory>()
            ? $container->make<\Illuminate\View\Factory>()
            : null;
    }

    protected function convertExceptionToResponse(
        \Throwable $e,
    ): \Illuminate\Http\Response {
        return new \Illuminate\Http\Response(
            $this->renderExceptionContent($e),
            $this->statusFor($e),
            dict['Content-Type' => 'text/html; charset=UTF-8'],
        );
    }

    // The error page: in debug mode a bound ExceptionRenderer renders it,
    // as Laravel's does; otherwise (or when that renderer throws) a plain
    // page with the status and the public message, where Laravel falls
    // back to Symfony's error page.
    protected function renderExceptionContent(\Throwable $e): string {
        if ($this->debug) {
            $container = \Illuminate\Container\Container::getInstance();
            if (
                $container->bound<
                    \Illuminate\Contracts\Foundation\ExceptionRenderer,
                >()
            ) {
                try {
                    return $container->make<
                        \Illuminate\Contracts\Foundation\ExceptionRenderer,
                    >()
                        ->render($e);
                } catch (\Throwable $_) {
                }
            }
        }
        $status = $this->statusFor($e);
        $message = (string)(
            $this->convertExceptionToArray($e, $status)['message'] ?? ''
        );
        return '<!doctype html><title>'.
            $status.
            '</title><h1>'.
            $status.
            '</h1><p>'.
            \htmlspecialchars($message, \ENT_QUOTES).
            '</p>';
    }

    // Writes the error to the console, as Laravel's renderForConsole.
    public async function renderForConsole(
        \Illuminate\Console\OutputStyle $output,
        \Throwable $e,
    ): Awaitable<void> {
        await $output->error(
            \get_class($e).
            ($e->getMessage() === '' ? '' : ': '.$e->getMessage()),
        );
    }

    // Adds an HTTP error's headers and the no-store and nosniff headers.
    private function withErrorHeaders<T as \Illuminate\Http\Response>(
        \Throwable $e,
        T $response,
    ): T {
        $headers = dict[];
        if ($e is ThrottleRequestsException && $this->isHttpException($e)) {
            $headers = $e->getHeaders();
        } else if ($e is \Hacklar\HttpError) {
            $headers = $e->headers;
        }
        foreach ($headers as $key => $value)
            $response->headers[$key] = $value;
        $response->headers['Cache-Control'] = 'no-store';
        $response->headers['X-Content-Type-Options'] = 'nosniff';
        return $response;
    }
}
