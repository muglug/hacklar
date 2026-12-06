namespace Illuminate\Routing;

use namespace HH\Lib\{C, Dict, Vec};
use type \Illuminate\Http\{Request, Response};

final class Route {
    use CreatesRegularExpressionRouteConstraints;

    private ?dict<string, mixed> $parameters = null;
    private ?dict<string, string> $originalParameters = null;
    private vec<RouteMiddleware> $excludedMiddleware = vec[];
    public bool $isFallback = false;
    public ResourceConstraints $wheres = dict[];

    public function __construct(
        private vec<\Hacklar\Method> $methods,
        private string $uri,
        private \Hacklar\Handler $action,
        private vec<RouteMiddleware> $middleware = vec[],
        private string $namePrefix = '',
        private ?string $name = null,
    ) {}

    public function methods(): vec<\Hacklar\Method> {
        return $this->methods;
    }

    public function uri(): string {
        return $this->uri;
    }

    public function getName(): ?string {
        return $this->name;
    }

    public function name(string $name): this {
        $this->name = ($this->name ?? $this->namePrefix).$name;
        return $this;
    }

    public function getAction(): \Hacklar\Handler {
        return $this->action;
    }

    public function gatherMiddleware(): vec<RouteMiddleware> {
        return $this->middleware;
    }

    public function middleware(RouteMiddlewareList $middleware): this {
        $this->middleware = Vec\concat(
            $this->middleware,
            $middleware is vec<_> ? $middleware : vec[$middleware],
        );
        return $this;
    }

    public function withoutMiddleware(RouteMiddlewareList $middleware): this {
        $this->excludedMiddleware = Vec\concat(
            $this->excludedMiddleware,
            $middleware is vec<_> ? $middleware : vec[$middleware],
        );
        return $this;
    }

    public function excludedMiddleware(): vec<RouteMiddleware> {
        return $this->excludedMiddleware;
    }

    <<__Override>>
    public function where(ResourceConstraints $wheres): this {
        $this->wheres = Dict\merge($this->wheres, $wheres);
        return $this;
    }

    public function fallback(): this {
        $this->isFallback = true;
        return $this;
    }

    public function bind(dict<string, string> $parameters): this {
        $this->originalParameters = $parameters;
        $this->parameters = $parameters;
        return $this;
    }

    public function parameters(): dict<string, mixed> {
        $parameters = $this->parameters;
        if ($parameters is null)
            throw new \LogicException('Route is not bound.');
        return $parameters;
    }

    public function originalParameters(): dict<string, string> {
        $parameters = $this->originalParameters;
        if ($parameters is null)
            throw new \LogicException('Route is not bound.');
        return $parameters;
    }

    public function parameter(string $name, mixed $default = null): mixed {
        $parameters = $this->parameters();
        return
            C\contains_key($parameters, $name) ? $parameters[$name] : $default;
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Route parameter lookups accept explicit defaults. */
    public function originalParameter(
        string $name,
        ?string $default = null,
    ): ?string {
        return $this->originalParameters()[$name] ?? $default;
    }

    public function setParameter(string $name, mixed $value): void {
        $parameters = $this->parameters();
        $parameters[$name] = $value;
        $this->parameters = $parameters;
    }

    public function run(Request $request): Awaitable<Response> {
        $action = $this->getAction();
        return $action($request);
    }
}
