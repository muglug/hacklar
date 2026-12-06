namespace Lara;

use namespace HH\Lib\C;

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

  public function withRouting(
    (function(Router, Services): void) $register,
  ): this {
    $register($this->routes, $this->services);
    return $this;
  }

  public function withMiddleware(Middleware $middleware): this {
    $this->middleware[] = $middleware;
    return $this;
  }

  public async function handle(Request $request): Awaitable<Response> {
    $next = (Request $r) ==> $this->routes->dispatch($r);
    for ($i = C\count($this->middleware) - 1; $i >= 0; $i--) {
      $mw = $this->middleware[$i];
      $inner = $next;
      $next = (Request $r) ==> $mw($r, $inner);
    }
    try {
      return await $next($request);
    } catch (HttpError $error) {
      return Response::json(
        shape('message' => $error->getMessage()),
        $error->status,
      );
    }
  }
}
