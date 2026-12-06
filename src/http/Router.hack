namespace Lara;

use namespace HH\Lib\{C, Str, Vec};

final class Router {
  private dict<string, dict<string, Handler>> $routes = dict[];
  private dict<string, dict<string, BoundHandler>> $bindings = dict[];

  public function on(Method $method, string $path, Handler $handler): void {
    $routes = $this->routes[$path] ?? dict[];
    invariant(
      !C\contains_key($routes, $method),
      'Duplicate route %s %s',
      $method,
      $path,
    );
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
    invariant(
      Str\ends_with($pattern, '/{id}'),
      'A model route must end in /{id}',
    );
    $prefix = Str\strip_suffix($pattern, '/{id}');
    $routes = $this->bindings[$prefix] ?? dict[];
    invariant(
      !C\contains_key($routes, Method::GET),
      'Duplicate model route %s',
      $pattern,
    );
    $routes[Method::GET] = async (Request $r, int $id) ==> {
      $model = await $find($id);
      if ($model is null) throw new HttpError(404, 'Not found');
      return await $handler($r, $model);
    };
    $this->bindings[$prefix] = $routes;
  }

  private static function methodError(vec<string> $allowed): Response {
    $r = Response::json(shape('message' => 'Method not allowed'), 405);
    $r->headers['Allow'] = Str\join($allowed, ', ');
    return $r;
  }

  public async function dispatch(Request $request): Awaitable<Response> {
    $routes = $this->routes[$request->path] ?? null;
    if ($routes is nonnull) {
      $handler = $routes[$request->method] ?? null;
      if ($handler is null) return self::methodError(Vec\keys($routes));
      return await $handler($request);
    }
    $slash = Str\search_last($request->path, '/');
    if ($slash is int) {
      $text = Str\slice($request->path, $slash + 1);
      $prefix = Str\slice($request->path, 0, $slash);
      $bound = $this->bindings[$prefix] ?? null;
      if ($bound is nonnull && $text === (string)(int)$text) {
        $handler = $bound[$request->method] ?? null;
        if ($handler is null)
          return self::methodError(Vec\keys($bound));
        return await $handler($request, (int)$text);
      }
    }
    throw new HttpError(404, 'Not found');
  }
}
