namespace Illuminate\Foundation;

use namespace HH\Lib\C;
final class Application {
  public \Illuminate\Foundation\Exceptions\Handler $errors;
  private \Illuminate\Container\Container $services;
  private \Illuminate\Routing\Router $routes;
  private ?\Lara\Telemetry $telemetry = null;
  private ?\Illuminate\Http\Middleware\HandleCors $cors = null;
  private vec<\Lara\Middleware> $middleware = vec[];
  private function __construct(
    ?\Illuminate\Foundation\Exceptions\Handler $errors,
  ) {
    $this->errors = $errors ?? new \Illuminate\Foundation\Exceptions\Handler();
    $this->routes = new \Illuminate\Routing\Router();
    $this->services = new \Illuminate\Container\Container();
  }
  public static function configure(
    ?\Illuminate\Foundation\Exceptions\Handler $errors = null,
  ): \Illuminate\Foundation\Application {
    return new \Illuminate\Foundation\Application($errors);
  }

  public function withServices(
    (function(\Illuminate\Container\Container): void) $register,
  ): this {
    $register($this->services);
    return $this;
  }

  public function service<<<__Enforceable>> reify T as nonnull>(): T {
    return $this->services->get<T>();
  }

  public function withRouting(
    (function(
      \Illuminate\Routing\Router,
      \Illuminate\Container\Container,
    ): void) $register,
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
      ->get<\Illuminate\Routing\UrlGenerator>()
      ->route($this->routes, $name, $parameters, $query, $expires);
  }

  public function withMiddleware(\Lara\Middleware $middleware): this {
    $this->middleware[] = $middleware;
    return $this;
  }

  public function withCors(\Illuminate\Http\Middleware\HandleCors $cors): this {
    $this->cors = $cors;
    return $this;
  }

  public function withTelemetry(\Lara\Telemetry $telemetry): this {
    $this->telemetry = $telemetry;
    return $this;
  }

  public function routes(): vec<\Lara\RouteInfo> {
    return $this->routes->getRoutes();
  }
  public async function handle(
    \Illuminate\Http\Request $request,
  ): Awaitable<\Illuminate\Http\Response> {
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

  private function handleCors(
    \Illuminate\Http\Request $request,
  ): Awaitable<\Illuminate\Http\Response> {
    $cors = $this->cors;
    return $cors is null
      ? $this->dispatch($request)
      : $cors->handle($request, $r ==> $this->dispatch($r));
  }

  private async function dispatch(
    \Illuminate\Http\Request $request,
  ): Awaitable<\Illuminate\Http\Response> {
    $next = (\Illuminate\Http\Request $r) ==> $this->routes->dispatch($r);
    for ($i = C\count($this->middleware) - 1; $i >= 0; $i--) {
      $mw = $this->middleware[$i];
      $inner = $next;
      $next = (\Illuminate\Http\Request $r) ==> $mw($r, $inner);
    }
    try {
      return await $next($request);
    } catch (\Throwable $error) {
      return await $this->errors->handleAsync($request, $error);
    }
  }
}
