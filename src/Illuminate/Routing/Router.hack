namespace Illuminate\Routing;

use namespace HH\Lib\{C, Regex, Str, Vec};
final class Router {
  private dict<
    string,
    shape('method' => string, 'path' => string, 'bound' => bool),
  > $registration = dict[];
  private dict<string, dict<string, string>> $routeNames = dict[];
  private dict<string, dict<string, (function(string): bool)>> $constraints =
    dict[];

  private dict<string, dict<string, \Lara\Handler>> $routes = dict[];
  private dict<string, dict<string, \Lara\BoundHandler>> $bindings = dict[];

  private dict<string, string> $names = dict[];
  private dict<string, dict<string, \Lara\Handler>> $patterns = dict[];
  private ?\Lara\Handler $fallback = null;

  private string $prefix = '';
  private string $namePrefix = '';
  private vec<\Lara\Middleware> $groupMiddleware = vec[];

  public function group(
    string $prefix,
    string $namePrefix,
    vec<\Lara\Middleware> $middleware,
    (function(\Illuminate\Routing\Router): void) $register,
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
    \Lara\Handler $handler,
    vec<\Lara\Middleware> $middleware,
  ): \Lara\Handler {
    foreach (Vec\reverse($middleware) as $mw) {
      $next = $handler;
      $handler = (\Illuminate\Http\Request $r) ==> $mw($r, $next);
    }
    return $handler;
  }

  public function apiResource(
    string $name,
    string $path,
    shape(
      'index' => \Lara\Handler,
      'store' => \Lara\Handler,
      'show' => \Lara\Handler,
      'update' => \Lara\Handler,
      'destroy' => \Lara\Handler,
    ) $actions,
  ): void {
    $item = $path.'/{id}';
    $this->named(\Lara\Method::GET, $name.'.index', $path, $actions['index']);
    $this->named(\Lara\Method::POST, $name.'.store', $path, $actions['store']);
    $this->named(\Lara\Method::GET, $name.'.show', $item, $actions['show']);
    $this->named(\Lara\Method::PUT, $name.'.update', $item, $actions['update']);
    $this->addRoute(\Lara\Method::PATCH, $item, $actions['update']);
    $this->named(
      \Lara\Method::DELETE,
      $name.'.destroy',
      $item,
      $actions['destroy'],
    );
  }

  public function named(
    \Lara\Method $method,
    string $name,
    string $path,
    \Lara\Handler $handler,
    vec<\Lara\Middleware> $middleware = vec[],
  ): void {
    $name = $this->namePrefix.$name;
    $this->addRoute($method, $path, self::wrap($handler, $middleware));
    $path = $this->path($path);
    $this->names[$name] = $path;
    $names = $this->routeNames[$path] ?? dict[];
    $names[$method] = $name;
    if ($method === \Lara\Method::GET) $names[\Lara\Method::HEAD] = $name;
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

  public function getRoutes(): vec<\Lara\RouteInfo> {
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

  public function fallback(\Lara\Handler $handler): void {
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
  public function addRoute(
    \Lara\Method $method,
    string $path,
    \Lara\Handler $handler,
  ): void {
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
    $routes[$method] = $handler;
    if ($method === \Lara\Method::GET) $routes[\Lara\Method::HEAD] = $handler;
    if ($dynamic) $this->patterns[$path] = $routes;
    else $this->routes[$path] = $routes;
    foreach (
      $method === \Lara\Method::GET
        ? vec[$method, \Lara\Method::HEAD]
        : vec[$method] as $verb
    )
      $this->registration[$verb.' '.$path] =
        shape('method' => $verb, 'path' => $path, 'bound' => false);
  }
  public function get(string $path, \Lara\Handler $handler): void {
    $this->addRoute(\Lara\Method::GET, $path, $handler);
  }

  public function postForm<T>(
    string $path,
    \Illuminate\Foundation\Http\FormRequest<T> $form,
    (function(
      \Illuminate\Http\Request,
      T,
    ): Awaitable<\Illuminate\Http\Response>) $handler,
  ): void {
    $this->addRoute(
      \Lara\Method::POST,
      $path,
      async $r ==> await $handler($r, await $form->validated($r)),
    );
  }

  public function getModel<T as nonnull>(
    string $pattern,
    (function(int): Awaitable<?T>) $find,
    (function(
      \Illuminate\Http\Request,
      T,
    ): Awaitable<\Illuminate\Http\Response>) $handler,
  ): void {
    invariant(
      Str\ends_with($pattern, '/{id}'),
      'A model route must end in /{id}',
    );
    $prefix = Str\strip_suffix($this->path($pattern), '/{id}');
    $routes = $this->bindings[$prefix] ?? dict[];
    $resolved = self::wrap(
      async $r ==> {
        $id = (int)($r->parameters['id'] ?? '');
        $model = await $find($id);
        if ($model is null) throw new \Lara\HttpError(404, 'Not found');
        return await $handler($r, $model);
      },
      $this->groupMiddleware,
    );
    $routes[\Lara\Method::GET] = (\Illuminate\Http\Request $r, int $id) ==> {
      $r->parameters['id'] = (string)$id;
      return $resolved($r);
    };
    $this->bindings[$prefix] = $routes;
    foreach (vec[\Lara\Method::GET, \Lara\Method::HEAD] as $verb)
      $this->registration[$verb.' '.$prefix.'/{id}'] =
        shape('method' => $verb, 'path' => $prefix.'/{id}', 'bound' => true);
  }

  private static function methodError(
    string $method,
    vec<string> $methods,
  ): \Illuminate\Http\Response {
    $allowed = keyset($methods);
    if (C\contains($allowed, 'GET')) $allowed[] = 'HEAD';
    if ($method === 'OPTIONS')
      return new \Illuminate\Http\Response(
        200,
        '',
        dict['Allow' => Str\join($allowed, ', ')],
      );
    $r = \Illuminate\Http\Response::json(
      shape('message' => 'Method not allowed'),
      405,
    );
    $r->headers['Allow'] = Str\join($allowed, ', ');
    return $r;
  }

  public async function dispatch(
    \Illuminate\Http\Request $request,
  ): Awaitable<\Illuminate\Http\Response> {
    $allowed = keyset[];
    foreach ($this->registration as $entry) {
      $pattern = $entry['path'];
      $method = $entry['method'];
      $params = self::match($pattern, $request->path);
      if ($params is null) continue;
      $names = $this->routeNames[$pattern] ?? dict[];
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
      if (!$matches) continue;
      $allowed[] = $method;
      if ($method !== $request->method) continue;
      $request->route = $pattern;
      $request->parameters = $params;
      if ($entry['bound']) {
        $id = $params['id'] ?? '';
        if (\filter_var($id, \FILTER_VALIDATE_INT) === false)
          throw new \Lara\HttpError(404, 'Not found');
        $prefix = Str\strip_suffix($pattern, '/{id}');
        $bound = $this->bindings[$prefix][\Lara\Method::GET] ?? null;
        invariant($bound is nonnull, 'Missing model route binding');
        return await $bound($request, (int)$id);
      }
      $handler = (
        $this->routes[$pattern] ?? $this->patterns[$pattern]
      )[$method];
      return await $handler($request);
    }
    $fallback = $this->fallback;
    if (
      $fallback is nonnull &&
      C\contains(keyset['GET', 'HEAD'], $request->method)
    ) return await $fallback($request);
    if (!C\is_empty($allowed))
      return self::methodError($request->method, vec($allowed));
    throw new \Lara\HttpError(404, 'Not found');
  }
}
