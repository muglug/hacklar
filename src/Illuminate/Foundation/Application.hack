namespace Illuminate\Foundation;

use namespace HH\Lib\{C, Str};
use type Illuminate\Foundation\Configuration\ApplicationBuilder;

final class Application {
  public \Illuminate\Foundation\Exceptions\Handler $errors;
  private string $basePath;
  private \Illuminate\Container\Container $services;
  private \Illuminate\Routing\Router $routes;
  private ?\Lara\Telemetry $telemetry = null;
  private ?\Illuminate\Http\Middleware\HandleCors $cors = null;
  private vec<\Lara\Middleware> $middleware = vec[];
  public function __construct(
    ?string $basePath = null,
    ?\Illuminate\Foundation\Exceptions\Handler $errors = null,
  ) {
    $this->basePath = Str\trim_right($basePath ?? self::inferBasePath(), '\\/');
    $this->errors = $errors ?? new \Illuminate\Foundation\Exceptions\Handler();
    $this->routes = new \Illuminate\Routing\Router();
    $this->services = new \Illuminate\Container\Container();
  }
  public static function configure(
    ?string $basePath = null,
    ?\Illuminate\Foundation\Exceptions\Handler $errors = null,
  ): ApplicationBuilder {
    return new ApplicationBuilder(new self($basePath, $errors));
  }

  public static function inferBasePath(): string {
    foreach (vec['_ENV', '_SERVER'] as $name) {
      $global = \HH\global_get($name);
      if ($global is dict<_, _>) {
        $configured = $global['APP_BASE_PATH'] ?? null;
        if ($configured is string) return $configured;
      }
    }
    $configured = \getenv('APP_BASE_PATH');
    if ($configured is string) return $configured;
    $current = \getcwd();
    return
      $current is string ? $current : \dirname(\dirname(\dirname(__DIR__)));
  }

  public function basePath(string $path = ''): string {
    if ($path === '') return $this->basePath;
    return $this->basePath.
      \DIRECTORY_SEPARATOR.
      Str\trim_left($path, \DIRECTORY_SEPARATOR);
  }

  /* HAKANA_IGNORE[UnusedReturnValue] Preserve fluent reconfiguration on running applications. */
  public function withServices(
    (function(\Illuminate\Container\Container): void) $register,
  ): this {
    $register($this->services);
    return $this;
  }

  public function service<<<__Enforceable>> reify T as nonnull>(): T {
    return $this->services->get<T>();
  }

  /* HAKANA_IGNORE[UnusedReturnValue] Preserve fluent reconfiguration on running applications. */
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

  /* HAKANA_IGNORE[UnusedReturnValue] Preserve fluent reconfiguration on running applications. */
  public function withMiddleware(\Lara\Middleware $middleware): this {
    $this->middleware[] = $middleware;
    return $this;
  }

  /* HAKANA_IGNORE[UnusedReturnValue] Preserve fluent reconfiguration on running applications. */
  public function withCors(\Illuminate\Http\Middleware\HandleCors $cors): this {
    $this->cors = $cors;
    return $this;
  }

  /* HAKANA_IGNORE[UnusedReturnValue] Preserve fluent reconfiguration on running applications. */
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
