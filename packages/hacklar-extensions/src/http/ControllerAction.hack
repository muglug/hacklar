namespace Hacklar;

use type Illuminate\Routing\RouteMiddleware;

final class ControllerAction {
    public function __construct(
        private classname<nonnull> $controller,
        private string $method,
        private Handler $handler,
        private vec<RouteMiddleware> $middleware,
    ) {}

    public function controller(): classname<nonnull> {
        return $this->controller;
    }

    public function method(): string {
        return $this->method;
    }

    public function handler(): Handler {
        return $this->handler;
    }

    public function middleware(): vec<RouteMiddleware> {
        return $this->middleware;
    }
}
