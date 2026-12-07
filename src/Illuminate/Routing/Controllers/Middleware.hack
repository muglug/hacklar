namespace Illuminate\Routing\Controllers;

use type Illuminate\Routing\{RouteMiddleware, RouteMiddlewareList};

case type ControllerMiddlewareDefinition = RouteMiddleware | Middleware;
case type ControllerMethodList = string | vec<string>;

final class Middleware {
    public function __construct(
        public RouteMiddlewareList $middleware,
        public ?vec<string> $only = null,
        public ?vec<string> $except = null,
    ) {}

    public function only(ControllerMethodList $only): this {
        $this->only = $only is string ? vec[$only] : $only;
        return $this;
    }

    public function except(ControllerMethodList $except): this {
        $this->except = $except is string ? vec[$except] : $except;
        return $this;
    }
}
