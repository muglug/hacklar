namespace Lara;

use namespace HH\Lib\Str;
use type Facebook\XHP\HTML\{h1, main, p};

type ErrorRenderer = (function(Request, \Throwable): ?Response);
type AsyncErrorRenderer = (function(
  Request,
  \Throwable,
  int,
): Awaitable<?Response>);
type ErrorReporter = (function(Request, \Throwable): void);

final class ErrorHandler {
  private vec<ErrorRenderer> $renderers = vec[];
  private vec<AsyncErrorRenderer> $asyncRenderers = vec[];
  private vec<ErrorReporter> $reporters = vec[];
  public function __construct(
    private bool $debug = false,
    private ?Logger $logger = null,
  ) {}
  public function renderUsing(ErrorRenderer $render): void {
    $this->renderers[] = $render;
  }
  public function renderAsyncUsing(AsyncErrorRenderer $render): void {
    $this->asyncRenderers[] = $render;
  }
  public function reportUsing(ErrorReporter $report): void {
    $this->reporters[] = $report;
  }

  private function report(Request $request, \Throwable $error): int {
    $status = $error is ValidationError
      ? 422
      : ($error is HttpError ? $error->status : 500);
    if ($status >= 500) {
      ($request->logger ?? $this->logger)?->log(
        LogLevel::ERROR,
        'Unhandled HTTP error',
        dict[
          'exception' => \get_class($error),
          'message' => $error->getMessage(),
          'route' => $request->route,
        ],
      );
      foreach ($this->reporters as $report)
        $report($request, $error);
    }
    return $status;
  }
  private function custom(Request $request, \Throwable $error): ?Response {
    foreach ($this->renderers as $render) {
      $response = $render($request, $error);
      if ($response is nonnull) return $response;
    }
    return null;
  }
  public function handle(Request $request, \Throwable $error): Response {
    $status = $this->report($request, $error);
    return $this->custom($request, $error) ??
      \HH\Asio\join($this->defaultResponse($request, $error, $status));
  }
  public async function handleAsync(
    Request $request,
    \Throwable $error,
  ): Awaitable<Response> {
    $status = $this->report($request, $error);
    $custom = $this->custom($request, $error);
    if ($custom is nonnull) return $custom;
    foreach ($this->asyncRenderers as $render) {
      try {
        $response = await $render($request, $error, $status);
        if ($response is nonnull) return $response;
      } catch (\Throwable $failure) {
        ($request->logger ?? $this->logger)?->log(
          LogLevel::WARNING,
          'Custom error renderer failed',
          dict['exception' => \get_class($failure)],
        );
      }
    }
    return await $this->defaultResponse($request, $error, $status);
  }
  private async function defaultResponse(
    Request $request,
    \Throwable $error,
    int $status,
  ): Awaitable<Response> {
    $message =
      $status >= 500 && !$this->debug ? 'Server Error' : $error->getMessage();
    $json = dict['message' => $message];
    if ($error is ValidationError) $json['errors'] = $error->errors;
    if ($this->debug && $status >= 500) $json['exception'] = \get_class($error);
    if (
      $request->prefers(vec['application/json', 'text/html']) === 'text/html' &&
      !Str\starts_with($request->path, '/api/')
    ) {
      $response = await View::page(
        new Head((string)$status),
        <main><h1>{$status}</h1><p>{$message}</p></main>,
      );
      $response->status = $status;
    } else $response = Response::json($json, $status);
    if ($error is HttpError)
      foreach ($error->headers as $key => $value)
        $response->headers[$key] = $value;
    $response->headers['Cache-Control'] = 'no-store';
    $response->headers['X-Content-Type-Options'] = 'nosniff';
    return $response;
  }
}
