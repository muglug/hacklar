namespace Hacklar;

use type HackCompat\{Handler};

use type Illuminate\Routing\RouteMiddleware;
use type Illuminate\Routing\Controllers\ControllerMiddlewareDefinition;

type DeclaredControllerMiddleware =
    (function(): vec<ControllerMiddlewareDefinition>);

final class ControllerAction {
    public function __construct(
        private classname<nonnull> $controller,
        private string $method,
        private Handler $handler,
        private vec<RouteMiddleware> $middleware,
        private ?DeclaredControllerMiddleware $declaredMiddleware = null,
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

    public function declaredMiddleware(): vec<ControllerMiddlewareDefinition> {
        $provider = $this->declaredMiddleware;
        return $provider is null ? vec[] : $provider();
    }

    public function middleware(): vec<RouteMiddleware> {
        return $this->middleware;
    }
}
