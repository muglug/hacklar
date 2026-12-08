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
final class Handler {
    private vec<classname<\Throwable>> $dontReport = vec[];
    private vec<classname<\Throwable>> $internalDontReport = vec[
        HttpResponseException::class,
        AuthorizationException::class,
        \Illuminate\Auth\AuthenticationException::class,
        RecordsNotFoundException::class,
        ValidationException::class,
        ThrottleRequestsException::class,
    ];
    private vec<(function(\Throwable): bool)> $dontReportCallbacks = vec[];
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
        // Laravel ignores every HTTP exception; server errors still report.
        if ($e is \Hacklar\HttpError && $e->status < 500) return true;
        foreach (
            Vec\concat($this->dontReport, $this->internalDontReport) as $type
        )
            if (self::isA($e, $type)) return true;
        foreach ($this->dontReportCallbacks as $callback)
            if ($callback($e)) return true;
        return false;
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
            : !self::rendersHtml($request);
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

    public function report(
        \Illuminate\Http\Request $request,
        \Throwable $error,
    ): int {
        $error = $this->mapException($error);
        if ($error is HttpResponseException)
            return $error->getResponse()->status;
        if ($error is AuthorizationException) return $error->status() ?? 403;
        if ($error is \Illuminate\Auth\AuthenticationException) return 401;
        if ($error is RecordsNotFoundException) return 404;
        if ($error is ValidationException)
            return $error->getResponse()?->status ?? $error->status;
        $status = $error is ThrottleRequestsException
            ? $error->getStatusCode()
            : ($error is \Hacklar\HttpError ? $error->status : 500);
        if ($this->shouldReport($error)) {
            if ($this->withoutDuplicates)
                $this->reportedExceptionMap[(string)\spl_object_hash($error)] =
                    $error;
            foreach ($this->reportCallbacks as $callback)
                if ($callback($error) === false) return $status;
            ($request->logger ?? $this->logger)?->log(
                $this->mapLogLevel($error),
                'Unhandled HTTP error',
                $this->buildExceptionContext($request, $error),
            );
            foreach ($this->reporters as $report)
                $report($request, $error);
        }
        return $status;
    }
    private function custom(
        \Illuminate\Http\Request $request,
        \Throwable $error,
    ): ?\Illuminate\Http\Response {
        foreach ($this->renderers as $render) {
            $response = $render($request, $error);
            if ($response is nonnull) return $response;
        }
        return null;
    }
    public function handle(
        \Illuminate\Http\Request $request,
        \Throwable $error,
    ): \Illuminate\Http\Response {
        $this->rethrowUnlessHandled($request, $error);
        $error = $this->mapException($error);
        $status = $this->report($request, $error);
        $response = $this->custom($request, $error) ??
            \HH\Asio\join($this->defaultResponse($request, $error, $status));
        return Precognition::prepareResponse($request, $response);
    }
    public async function handleAsync(
        \Illuminate\Http\Request $request,
        \Throwable $error,
    ): Awaitable<\Illuminate\Http\Response> {
        $this->rethrowUnlessHandled($request, $error);
        $error = $this->mapException($error);
        $status = $this->report($request, $error);
        $response = await $this->renderAsync($request, $error, $status);
        return Precognition::prepareResponse($request, $response);
    }

    private async function renderAsync(
        \Illuminate\Http\Request $request,
        \Throwable $error,
        int $status,
    ): Awaitable<\Illuminate\Http\Response> {
        $custom = $this->custom($request, $error);
        if ($custom is nonnull) return $custom;
        foreach ($this->asyncRenderers as $render) {
            try {
                $response = await $render($request, $error, $status);
                if ($response is nonnull) return $response;
            } catch (\Throwable $failure) {
                ($request->logger ?? $this->logger)?->log(
                    \Hacklar\LogLevel::WARNING,
                    'Custom error renderer failed',
                    dict['exception' => \get_class($failure)],
                );
            }
        }
        return await $this->defaultResponse($request, $error, $status);
    }
    public async function renderValidationRedirect(
        \Illuminate\Http\Request $request,
        ValidationException $error,
    ): Awaitable<?\Illuminate\Http\Response> {
        if (
            $error->getResponse() is nonnull ||
            $error->redirectTo is null ||
            !self::rendersHtml($request) ||
            $request->expectsJson()
        ) return null;

        return await $this->handleAsync($request, $error);
    }

    private static function rendersHtml(
        \Illuminate\Http\Request $request,
    ): bool {
        return $request->prefers(vec['application/json', 'text/html']) ===
            'text/html' &&
            !Str\starts_with($request->path, '/api/');
    }

    private async function defaultResponse(
        \Illuminate\Http\Request $request,
        \Throwable $error,
        int $status,
    ): Awaitable<\Illuminate\Http\Response> {
        if ($error is HttpResponseException) return $error->getResponse();
        $html = !$this->shouldReturnJson($request, $error);
        if ($error is \Illuminate\Auth\AuthenticationException) {
            // Laravel's unauthenticated(): browsers go to the login page,
            // remembering the intended URL.
            $redirect = $error->redirectTo($request);
            if ($redirect is nonnull && $html && !$request->expectsJson())
                return \Illuminate\Routing\UrlGenerator::localTarget(
                    $request,
                    $redirect,
                ) ===
                    $redirect
                    ? \Hacklar\BrowserAuth::redirect($request, $redirect, true)
                    : new \Illuminate\Http\RedirectResponse($redirect, 302);
        }
        if ($error is ValidationException) {
            $response = $error->getResponse();
            if ($response is nonnull) return $response;
            $redirect = $error->redirectTo;
            if ($redirect is nonnull && $html && !$request->expectsJson()) {
                return $this->validationRedirect($request, $error, $redirect);
            }
        }
        $json = $this->convertExceptionToArray($error, $status);
        $message = (string)($json['message'] ?? '');
        if ($html) {
            $response = await \Hacklar\View::page(
                new \Laravel\Head\Head((string)$status),
                <main><h1>{$status}</h1><p>{$message}</p></main>,
            );
            $response->status = $status;
        } else $response = \Illuminate\Http\Response::json($json, $status);
        $headers = dict[];
        if ($this->isHttpException($error)) {
            if ($error is ThrottleRequestsException) {
                $headers = $error->getHeaders();
            } else if ($error is \Hacklar\HttpError) {
                $headers = $error->headers;
            }
        }
        foreach ($headers as $key => $value)
            $response->headers[$key] = $value;
        $response->headers['Cache-Control'] = 'no-store';
        $response->headers['X-Content-Type-Options'] = 'nosniff';
        return $this->finalizeRenderedResponse($request, $response, $error);
    }

    private function validationRedirect(
        \Illuminate\Http\Request $request,
        ValidationException $error,
        string $url,
    ): \Illuminate\Http\Response {
        $response = new \Illuminate\Http\RedirectResponse($url, 302, dict[
            'Cache-Control' => 'no-store',
            'X-Content-Type-Options' => 'nosniff',
        ]);
        $session = $request->session;
        if ($session is nonnull) {
            $request->flashExcept(vec($this->dontFlash));
            $stored = $session->get('errors');
            $bags = $stored is dict<_, _> ? $stored : dict[];
            $bag = $request->input('_error_bag');
            $bags[$bag is string ? $bag : $error->errorBag] = $error->errors();
            $session->flash('errors', $bags);
        }
        return $response;
    }
}
