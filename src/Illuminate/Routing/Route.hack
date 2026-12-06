namespace Illuminate\Routing;

use namespace HH\Lib\C;
use type \Illuminate\Http\{Request, Response};

final class Route {
    private ?dict<string, mixed> $parameters = null;
    private ?dict<string, string> $originalParameters = null;
    public bool $isFallback = false;

    public function __construct(
        private vec<\Lara\Method> $methods,
        private string $uri,
        private \Lara\Handler $action,
        private vec<\Lara\Middleware> $middleware = vec[],
        private string $namePrefix = '',
        private ?string $name = null,
    ) {}

    public function methods(): vec<\Lara\Method> {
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

    public function getAction(): \Lara\Handler {
        return $this->action;
    }

    public function gatherMiddleware(): vec<\Lara\Middleware> {
        return $this->middleware;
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
