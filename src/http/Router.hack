namespace Lara;

use namespace HH\Lib\{C, Regex, Str, Vec};

type RouteInfo = shape('method' => string, 'path' => string, 'name' => ?string);
final class Router {
  private dict<string, dict<string, string>> $routeNames = dict[];
  private dict<string, dict<string, (function(string): bool)>> $constraints =
    dict[];

  private dict<string, dict<string, Handler>> $routes = dict[];
  private dict<string, dict<string, BoundHandler>> $bindings = dict[];

  private dict<string, string> $names = dict[];
  private dict<string, dict<string, Handler>> $patterns = dict[];
  private ?Handler $fallback = null;

  private string $prefix = '';
  private string $namePrefix = '';
  private vec<Middleware> $groupMiddleware = vec[];

  public function group(
    string $prefix,
    string $namePrefix,
    vec<Middleware> $middleware,
    (function(Router): void) $register,
  ): void {
    invariant(
      $prefix === '' ||
        (Str\starts_with($prefix, '/') && !Str\ends_with($prefix, '/')),
      'Invalid group prefix',
    );
    $previous = tuple($this->prefix, $this->namePrefix, $this->groupMiddleware);
    $this->prefix .= $prefix;
    $this->namePrefix .= $namePrefix;
    $this->groupMiddleware = Vec\concat($this->groupMiddleware, $middleware);
    try {
      $register($this);
    } finally {
      list($this->prefix, $this->namePrefix, $this->groupMiddleware) =
        $previous;
    }
  }

  private function path(string $path): string {
    return $this->prefix !== '' && $path === '/'
      ? $this->prefix
      : $this->prefix.$path;
  }

  private static function wrap(
    Handler $handler,
    vec<Middleware> $middleware,
  ): Handler {
    foreach (Vec\reverse($middleware) as $mw) {
      $next = $handler;
      $handler = (Request $r) ==> $mw($r, $next);
    }
    return $handler;
  }

  public function apiResource(
    string $name,
    string $path,
    shape(
      'index' => Handler,
      'store' => Handler,
      'show' => Handler,
      'update' => Handler,
      'destroy' => Handler,
    ) $actions,
  ): void {
    $item = $path.'/{id}';
    $this->named(Method::GET, $name.'.index', $path, $actions['index']);
    $this->named(Method::POST, $name.'.store', $path, $actions['store']);
    $this->named(Method::GET, $name.'.show', $item, $actions['show']);
    $this->named(Method::PUT, $name.'.update', $item, $actions['update']);
    $this->on(Method::PATCH, $item, $actions['update']);
    $this->named(Method::DELETE, $name.'.destroy', $item, $actions['destroy']);
  }

  public function named(
    Method $method,
    string $name,
    string $path,
    Handler $handler,
    vec<Middleware> $middleware = vec[],
  ): void {
    $name = $this->namePrefix.$name;
    invariant(
      !C\contains_key($this->names, $name),
      'Duplicate route name %s',
      $name,
    );
    $this->on($method, $path, self::wrap($handler, $middleware));
    $path = $this->path($path);
    $this->names[$name] = $path;
    $names = $this->routeNames[$path] ?? dict[];
    $names[$method] = $name;
    $this->routeNames[$path] = $names;
  }

  public function url(string $name, dict<string, string> $parameters): string {
    $segments = vec[];
    foreach (Str\split($this->names[$name], '/') as $part) {
      if (!Str\starts_with($part, '{')) {
        $segments[] = $part;
        continue;
      }
      $tail = self::catchAll($part);
      if ($tail is nonnull) {
        $components = Str\split($parameters[$tail] ?? '', '/');
        invariant(
          C\every($components, self::validPathComponent<>),
          'Missing or invalid URL parameter %s',
          $tail,
        );
        $segments =
          Vec\concat($segments, Vec\map($components, \rawurlencode<>));
        continue;
      }
      $optional = Str\ends_with($part, '?}');
      $key = Str\slice($part, 1, Str\length($part) - ($optional ? 3 : 2));
      $value = $parameters[$key] ?? null;
      if ($value is null && $optional) continue;
      invariant(
        $value is nonnull && $value !== '' && $value !== '.' && $value !== '..',
        'Missing or invalid URL parameter %s',
        $key,
      );
      $segments[] = \rawurlencode($value);
    }
    $path = Str\join($segments, '/');
    return $path === '' ? '/' : $path;
  }

  public function where(
    string $route,
    string $parameter,
    (function(string): bool) $allows,
  ): void {
    $pattern = $this->names[$route];
    invariant(
      Str\contains($pattern, '{'.$parameter.'}') ||
        Str\contains($pattern, '{'.$parameter.'?}') ||
        Str\contains($pattern, '{'.$parameter.'...}'),
      'Unknown route parameter',
    );
    $rules = $this->constraints[$route] ?? dict[];
    $rules[$parameter] = $allows;
    $this->constraints[$route] = $rules;
  }

  public function listing(): vec<RouteInfo> {
    $result = vec[];
    foreach (vec[$this->routes, $this->patterns] as $routes)
      foreach ($routes as $path => $methods)
        foreach ($methods as $method => $_)
          $result[] = shape(
            'method' => $method,
            'path' => $path,
            'name' => ($this->routeNames[$path] ?? dict[])[$method] ?? null,
          );
    foreach ($this->bindings as $prefix => $methods)
      foreach ($methods as $method => $_)
        $result[] =
          shape('method' => $method, 'path' => $prefix.'/{id}', 'name' => null);
    return $result;
  }

  public function fallback(Handler $handler): void {
    $this->fallback = $handler;
  }

  private static function catchAll(string $part): ?string {
    return Str\starts_with($part, '{') && Str\ends_with($part, '...}')
      ? Str\slice($part, 1, Str\length($part) - 5)
      : null;
  }

  private static function validPathComponent(string $part): bool {
    return $part !== '' &&
      $part !== '.' &&
      $part !== '..' &&
      !Regex\matches($part, re'#[/\\\\\x00-\x1f\x7f]#');
  }

  private static function match(
    string $pattern,
    string $path,
  ): ?dict<string, string> {
    $segments = Str\split($path, '/');
    $parts = Str\split($pattern, '/');
    $values = dict[];
    foreach ($parts as $i => $part) {
      $tail = self::catchAll($part);
      if ($tail is nonnull) {
        $components = Vec\map(Vec\drop($segments, $i), \rawurldecode<>);
        if (
          C\is_empty($components) ||
          !C\every($components, self::validPathComponent<>)
        )
          return null;
        $values[$tail] = Str\join($components, '/');
        return $values;
      }
      if (Str\starts_with($part, '{') && Str\ends_with($part, '}')) {
        $optional = Str\ends_with($part, '?}');
        $segment = $segments[$i] ?? '';
        if ($segment === '') {
          if ($optional) continue;
          return null;
        }
        $values[Str\slice($part, 1, Str\length($part) - ($optional ? 3 : 2))] =
          \rawurldecode($segment);
      } else if (($segments[$i] ?? null) !== $part) return null;
    }
    return C\count($segments) > C\count($parts) ? null : $values;
  }
  public function on(Method $method, string $path, Handler $handler): void {
    $path = $this->path($path);
    $parts = Str\split($path, '/');
    foreach ($parts as $i => $part) {
      $tail = self::catchAll($part);
      if ($tail is nonnull) {
        invariant(
          $i === C\count($parts) - 1,
          'Catch-all parameter must be last',
        );
        invariant(
          Regex\matches($tail, re'/^[A-Za-z_][A-Za-z0-9_-]*$/D'),
          'Invalid catch-all parameter name',
        );
      }
      if (Str\ends_with($part, '?}'))
        invariant(
          $i === C\count($parts) - 1,
          'Optional parameter must be last',
        );
    }
    $handler = self::wrap($handler, $this->groupMiddleware);
    $dynamic = Str\contains($path, '{');
    $routes = $dynamic
      ? ($this->patterns[$path] ?? dict[])
      : ($this->routes[$path] ?? dict[]);
    invariant(
      !C\contains_key($routes, $method),
      'Duplicate route %s %s',
      $method,
      $path,
    );
    $routes[$method] = $handler;
    if ($dynamic) $this->patterns[$path] = $routes;
    else $this->routes[$path] = $routes;
  }
  public function get(string $path, Handler $handler): void {
    $this->on(Method::GET, $path, $handler);
  }

  public function postForm<T>(
    string $path,
    FormRequest<T> $form,
    (function(Request, T): Awaitable<Response>) $handler,
  ): void {
    $this->on(
      Method::POST,
      $path,
      async $r ==> await $handler($r, await $form->validated($r)),
    );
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
    $prefix = Str\strip_suffix($this->path($pattern), '/{id}');
    $routes = $this->bindings[$prefix] ?? dict[];
    invariant(
      !C\contains_key($routes, Method::GET),
      'Duplicate model route %s',
      $pattern,
    );
    $resolved = self::wrap(
      async $r ==> {
        $id = (int)($r->parameters['id'] ?? '');
        $model = await $find($id);
        if ($model is null) throw new HttpError(404, 'Not found');
        return await $handler($r, $model);
      },
      $this->groupMiddleware,
    );
    $routes[Method::GET] = (Request $r, int $id) ==> {
      $r->parameters['id'] = (string)$id;
      return $resolved($r);
    };
    $this->bindings[$prefix] = $routes;
  }

  private static function methodError(
    string $method,
    vec<string> $methods,
  ): Response {
    $allowed = keyset($methods);
    if (C\contains($allowed, 'GET')) $allowed[] = 'HEAD';
    $allowed[] = 'OPTIONS';
    if ($method === 'OPTIONS')
      return new Response(204, '', dict['Allow' => Str\join($allowed, ', ')]);
    $r = Response::json(shape('message' => 'Method not allowed'), 405);
    $r->headers['Allow'] = Str\join($allowed, ', ');
    return $r;
  }

  public async function dispatch(Request $request): Awaitable<Response> {
    $routes = $this->routes[$request->path] ?? null;
    if ($routes is nonnull) {
      $request->route = $request->path;
      $handler = $routes[$request->method] ??
        ($request->method === 'HEAD' ? ($routes['GET'] ?? null) : null);
      if ($handler is null)
        return self::methodError($request->method, Vec\keys($routes));
      return await $handler($request);
    }
    $slash = Str\search_last($request->path, '/');
    if ($slash is int) {
      $text = Str\slice($request->path, $slash + 1);
      $prefix = Str\slice($request->path, 0, $slash);
      $bound = $this->bindings[$prefix] ?? null;
      if ($bound is nonnull && $text === (string)(int)$text) {
        $request->route = $prefix.'/{id}';
        $handler = $bound[$request->method] ??
          ($request->method === 'HEAD' ? ($bound['GET'] ?? null) : null);
        if ($handler is null)
          return self::methodError($request->method, Vec\keys($bound));
        return await $handler($request, (int)$text);
      }
    }
    $allowed = keyset[];
    foreach ($this->patterns as $pattern => $methods) {
      $params = self::match($pattern, $request->path);
      if ($params is null) continue;
      $names = $this->routeNames[$pattern] ?? dict[];
      $matching = dict[];
      foreach ($methods as $method => $handler) {
        $matches = true;
        foreach (
          $this->constraints[$names[$method] ?? ''] ?? dict[] as $key => $allows
        ) {
          $value = $params[$key] ?? null;
          if ($value is nonnull && !$allows($value)) {
            $matches = false;
            break;
          }
        }
        if ($matches) {
          $allowed[] = $method;
          $matching[$method] = $handler;
        }
      }
      $handler = $matching[$request->method] ??
        ($request->method === 'HEAD' ? ($matching['GET'] ?? null) : null);
      if ($handler is nonnull) {
        $request->route = $pattern;
        $request->parameters = $params;
        return await $handler($request);
      }
    }
    if (!C\is_empty($allowed))
      return self::methodError($request->method, vec($allowed));
    $fallback = $this->fallback;
    if ($fallback is nonnull) return await $fallback($request);
    throw new HttpError(404, 'Not found');
  }
}
