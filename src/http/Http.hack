namespace Lara;

enum Method: string as string {
  GET = 'GET';
  POST = 'POST';
  PUT = 'PUT';
  PATCH = 'PATCH';
  DELETE = 'DELETE';
}

final class HttpError extends \RuntimeException {
  public function __construct(public int $status, string $message) {
    parent::__construct($message);
  }
}

final class Request {
  public function __construct(
    public string $method,
    public string $path,
    public string $body = '',
  ) {}

  public static function capture(): Request {
    $server = \HH\global_get('_SERVER') as dict<_, _>;
    $method = ($server['REQUEST_METHOD'] ?? null) as string;
    $uri = ($server['REQUEST_URI'] ?? null) as string;
    $parts = \explode('?', $uri, 2);
    $body = \file_get_contents('php://input');
    return new Request($method, $parts[0], $body as string);
  }

  public function jsonObject(): dict<arraykey, mixed> {
    $data = \json_decode($this->body, true);
    if (!($data is dict<_, _>)) throw new HttpError(400, 'Expected a JSON object');
    return $data;
  }
}

final class Response {
  public function __construct(
    public int $status,
    public string $body,
    public dict<string, string> $headers = dict[],
  ) {}

  public static function json(mixed $data, int $status = 200): Response {
    $encoded = \json_encode($data);
    invariant($encoded is string, 'Cannot encode response as JSON');
    return new Response($status, $encoded, dict['Content-Type' => 'application/json']);
  }

  public function send(): void {
    \http_response_code($this->status);
    foreach ($this->headers as $key => $value)
      \header($key.': '.$value);
    echo $this->body;
  }
}

abstract class FormRequest<+T> {
  abstract public function validate(Request $request): T;
}

type Handler = (function(Request): Awaitable<Response>);
type Middleware = (function(Request, Handler): Awaitable<Response>);
type BoundHandler = (function(Request, int): Awaitable<Response>);

final class Router {
  private dict<string, dict<string, Handler>> $routes = dict[];
  private dict<string, dict<string, BoundHandler>> $bindings = dict[];

  public function on(Method $method, string $path, Handler $handler): void {
    $routes = $this->routes[$path] ?? dict[];
    invariant(!\array_key_exists($method, $routes), 'Duplicate route %s %s', $method, $path);
    $routes[$method] = $handler;
    $this->routes[$path] = $routes;
  }
  public function get(string $path, Handler $handler): void {
    $this->on(Method::GET, $path, $handler);
  }

  public function postForm<T>(
    string $path,
    FormRequest<T> $form,
    (function(Request, T): Awaitable<Response>) $handler,
  ): void {
    $this->on(Method::POST, $path, $r ==> $handler($r, $form->validate($r)));
  }

  public function getModel<T as nonnull>(
    string $pattern,
    (function(int): Awaitable<?T>) $find,
    (function(Request, T): Awaitable<Response>) $handler,
  ): void {
    invariant(\substr($pattern, -5) === '/{id}', 'A model route must end in /{id}');
    $prefix = \substr($pattern, 0, -5) as string;
    $routes = $this->bindings[$prefix] ?? dict[];
    invariant(!isset($routes[Method::GET]), 'Duplicate model route %s', $pattern);
    $routes[Method::GET] = async (Request $r, int $id) ==> {
      $model = await $find($id);
      if ($model is null) throw new HttpError(404, 'Not found');
      return await $handler($r, $model);
    };
    $this->bindings[$prefix] = $routes;
  }

  private static function methodError(vec<string> $allowed): Response {
    $r = Response::json(shape('message' => 'Method not allowed'), 405);
    $r->headers['Allow'] = \implode(', ', $allowed);
    return $r;
  }

  public async function dispatch(Request $request): Awaitable<Response> {
    $routes = $this->routes[$request->path] ?? null;
    if ($routes is nonnull) {
      $handler = $routes[$request->method] ?? null;
      if ($handler is null) return self::methodError(vec(\array_keys($routes)));
      return await $handler($request);
    }
    $slash = \strrpos($request->path, '/');
    if ($slash is int) {
      $text = \substr($request->path, $slash + 1) as string;
      $prefix = \substr($request->path, 0, $slash) as string;
      $bound = $this->bindings[$prefix] ?? null;
      if ($bound is nonnull && $text === (string)(int)$text) {
        $handler = $bound[$request->method] ?? null;
        if ($handler is null) return self::methodError(vec(\array_keys($bound)));
        return await $handler($request, (int)$text);
      }
    }
    throw new HttpError(404, 'Not found');
  }
}

final class Application {
  private Services $services;
  private Router $routes;
  private vec<Middleware> $middleware = vec[];
  private function __construct() {
    $this->routes = new Router();
    $this->services = new Services();
  }
  public static function configure(): Application {
    return new Application();
  }

  public function withServices((function(Services): void) $register): this {
    $register($this->services);
    return $this;
  }

  public function withRouting((function(Router, Services): void) $register): this {
    $register($this->routes, $this->services);
    return $this;
  }

  public function withMiddleware(Middleware $middleware): this {
    $this->middleware[] = $middleware;
    return $this;
  }

  public async function handle(Request $request): Awaitable<Response> {
    $next = (Request $r) ==> $this->routes->dispatch($r);
    for ($i = \count($this->middleware) - 1; $i >= 0; $i--) {
      $mw = $this->middleware[$i];
      $inner = $next;
      $next = (Request $r) ==> $mw($r, $inner);
    }
    try {
      return await $next($request);
    } catch (HttpError $error) {
      return Response::json(shape('message' => $error->getMessage()), $error->status);
    }
  }
}
