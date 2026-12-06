namespace Lara;

use namespace HH\Lib\C;

final class Application {
  public ErrorHandler $errors;
  private Services $services;
  private Router $routes;
  private ?Telemetry $telemetry = null;
  private ?Cors $cors = null;
  private vec<Middleware> $middleware = vec[];
  private function __construct(?ErrorHandler $errors) {
    $this->errors = $errors ?? new ErrorHandler();
    $this->routes = new Router();
    $this->services = new Services();
  }
  public static function configure(?ErrorHandler $errors = null): Application {
    return new Application($errors);
  }

  public function withServices((function(Services): void) $register): this {
    $register($this->services);
    return $this;
  }

  public function service<<<__Enforceable>> reify T as nonnull>(): T {
    return $this->services->get<T>();
  }

  public function withRouting(
    (function(Router, Services): void) $register,
  ): this {
    $register($this->routes, $this->services);
    return $this;
  }

  public function signedRoute(
    string $name,
    dict<string, string> $parameters,
    int $expires,
    dict<string, string> $query = dict[],
  ): string {
    return $this->services
      ->get<SignedUrls>()
      ->route($this->routes, $name, $parameters, $query, $expires);
  }

  public function withMiddleware(Middleware $middleware): this {
    $this->middleware[] = $middleware;
    return $this;
  }

  public function withCors(Cors $cors): this {
    $this->cors = $cors;
    return $this;
  }

  public function withTelemetry(Telemetry $telemetry): this {
    $this->telemetry = $telemetry;
    return $this;
  }

  public function routes(): vec<RouteInfo> {
    return $this->routes->listing();
  }
  public async function handle(Request $request): Awaitable<Response> {
    if ($request->method === 'POST' && $request->isForm()) {
      $method = $request->form['_method'] ?? null;
      if (
        $method is string &&
        C\contains(
          keyset['PUT', 'PATCH', 'DELETE'],
          \HH\Lib\Str\uppercase($method),
        )
      ) $request->method = \HH\Lib\Str\uppercase($method);
    }
    $telemetry = $this->telemetry;
    $reply = $telemetry is null
      ? $this->handleCors($request)
      : $telemetry->handle($request, $r ==> $this->handleCors($r));
    $response = await $reply;
    if ($request->method === 'HEAD') $response->withoutBody();
    return $response;
  }

  private function handleCors(Request $request): Awaitable<Response> {
    $cors = $this->cors;
    return $cors is null
      ? $this->dispatch($request)
      : $cors->handle($request, $r ==> $this->dispatch($r));
  }

  private async function dispatch(Request $request): Awaitable<Response> {
    $next = (Request $r) ==> $this->routes->dispatch($r);
    for ($i = C\count($this->middleware) - 1; $i >= 0; $i--) {
      $mw = $this->middleware[$i];
      $inner = $next;
      $next = (Request $r) ==> $mw($r, $inner);
    }
    try {
      return await $next($request);
    } catch (\Throwable $error) {
      return await $this->errors->handleAsync($request, $error);
    }
  }
}
