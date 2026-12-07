namespace Illuminate\Foundation\Exceptions;

use namespace HH\Lib\{Keyset, Str};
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

final class Handler {
    private vec<\Hacklar\ErrorRenderer> $renderers = vec[];
    private vec<\Hacklar\AsyncErrorRenderer> $asyncRenderers = vec[];
    private vec<\Hacklar\ErrorReporter> $reporters = vec[];
    private keyset<arraykey> $dontFlash =
        keyset['current_password', 'password', 'password_confirmation'];
    public function __construct(
        private bool $debug = false,
        private ?\Illuminate\Log\Logger $logger = null,
    ) {}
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

    public function isDebugging(): bool {
        return $this->debug;
    }

    public function report(
        \Illuminate\Http\Request $request,
        \Throwable $error,
    ): int {
        if ($error is HttpResponseException)
            return $error->getResponse()->status;
        if ($error is AuthorizationException) return $error->status() ?? 403;
        if ($error is RecordsNotFoundException) return 404;
        if ($error is ValidationException)
            return $error->getResponse()?->status ?? $error->status;
        $status = $error is ThrottleRequestsException
            ? $error->getStatusCode()
            : ($error is \Hacklar\HttpError ? $error->status : 500);
        if ($status >= 500) {
            ($request->logger ?? $this->logger)?->log(
                \Hacklar\LogLevel::ERROR,
                'Unhandled HTTP error',
                dict[
                    'exception' => \get_class($error),
                    'message' => $error->getMessage(),
                    'route' => $request->route()?->uri(),
                ],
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
        $status = $this->report($request, $error);
        $response = $this->custom($request, $error) ??
            \HH\Asio\join($this->defaultResponse($request, $error, $status));
        return Precognition::prepareResponse($request, $response);
    }
    public async function handleAsync(
        \Illuminate\Http\Request $request,
        \Throwable $error,
    ): Awaitable<\Illuminate\Http\Response> {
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
        $html = self::rendersHtml($request);
        if ($error is ValidationException) {
            $response = $error->getResponse();
            if ($response is nonnull) return $response;
            $redirect = $error->redirectTo;
            if ($redirect is nonnull && $html && !$request->expectsJson()) {
                return $this->validationRedirect($request, $error, $redirect);
            }
        }
        $message = $error->getMessage();
        if (
            $status >= 500 && !$this->debug && !($error is ValidationException)
        ) {
            $message = 'Server Error';
        } else if (
            $error is RecordsNotFoundException &&
            !($error is ModelNotFoundException)
        ) {
            $message = 'Not found.';
        }
        $json = dict['message' => $message];
        if ($error is ValidationException) $json['errors'] = $error->errors();
        if ($this->debug && $status >= 500)
            $json['exception'] = \get_class($error);
        if ($html) {
            $response = await \Hacklar\View::page(
                new \Laravel\Head\Head((string)$status),
                <main><h1>{$status}</h1><p>{$message}</p></main>,
            );
            $response->status = $status;
        } else $response = \Illuminate\Http\Response::json($json, $status);
        $headers = $error is ThrottleRequestsException
            ? $error->getHeaders()
            : ($error is \Hacklar\HttpError ? $error->headers : dict[]);
        foreach ($headers as $key => $value)
            $response->headers[$key] = $value;
        $response->headers['Cache-Control'] = 'no-store';
        $response->headers['X-Content-Type-Options'] = 'nosniff';
        return $response;
    }

    private function validationRedirect(
        \Illuminate\Http\Request $request,
        ValidationException $error,
        string $url,
    ): \Illuminate\Http\Response {
        $response = new \Illuminate\Http\Response(
            302,
            '',
            dict[
                'Location' => $url,
                'Cache-Control' => 'no-store',
                'X-Content-Type-Options' => 'nosniff',
            ],
        );
        $session = $request->session;
        if ($session is nonnull) {
            $request->flashExcept(vec($this->dontFlash));
            $stored = $session->get('errors');
            $bags = $stored is dict<_, _> ? $stored : dict[];
            $bag = $request->inputValue('_error_bag');
            $bags[$bag is string ? $bag : $error->errorBag] = $error->errors();
            $session->flash('errors', $bags);
        }
        return $response;
    }
}
