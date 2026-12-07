namespace Illuminate\Routing;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Hacklar\{ControllerAction, DataPath, RouteDomain, RouteModelBinding};
use type Illuminate\Database\Eloquent\ModelNotFoundException;
use type Illuminate\Foundation\Precognition;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Controllers\Middleware;

case type RouteHandler = \HackCompat\Handler | ControllerAction;

type MissingRouteModelHandler = (function(
    Request,
    ModelNotFoundException,
): Awaitable<Response>);

final class Route {
    use \Illuminate\Support\Traits\Conditionable;

    use CreatesRegularExpressionRouteConstraints;
    use FiltersControllerMiddleware;

    private dict<string, RouteModelBinding> $modelBindings = dict[];
    private string $uri;
    private dict<string, ?string> $bindingFields;
    private ?bool $scopeBindings = null;
    private ?MissingRouteModelHandler $missing = null;
    private ?dict<string, mixed> $parameters = null;
    private ?dict<string, string> $originalParameters = null;
    private vec<RouteMiddleware> $excludedMiddleware = vec[];
    private ?\HackCompat\Handler $precognitiveAction = null;
    private ?int $lockSeconds = null;
    private ?int $waitSeconds = null;
    private RouteMetadata $metadata = dict[];
    public bool $isFallback = false;
    public ResourceConstraints $wheres = dict[];
    private dict<string, mixed> $defaults = dict[];
    private string $prefix = '';
    private ?bool $requiresHttps = null;
    private ?Router $router = null;

    public function __construct(
        private vec<\Hacklar\Method> $methods,
        RouteUriInput $uri,
        private RouteHandler $action,
        private vec<RouteMiddleware> $middleware = vec[],
        private string $namePrefix = '',
        private ?string $name = null,
        private ?RouteDomain $domain = null,
    ) {
        $this->uri = '';
        $this->bindingFields = dict[];
        $this->setParsedUri($uri is string ? RouteUri::parse($uri) : $uri);
    }

    // Laravel's setUri: the URI and the binding fields it declares.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function setUri(string $uri): this {
        $this->setParsedUri(RouteUri::parse($uri));
        return $this;
    }

    private dict<string, ?string> $pathBindingFields = dict[];

    private function setParsedUri(RouteUri $parsed): void {
        $this->uri = $parsed->uri;
        $this->pathBindingFields = $parsed->bindingFields;
        $domainFields = $this->domain?->bindingFields() ?? dict[];
        foreach ($this->pathParameterNames() as $parameter)
            invariant(
                !C\contains_key($domainFields, $parameter),
                'Route parameter %s occurs in both the host and path',
                $parameter,
            );
        $this->bindingFields =
            Dict\merge($domainFields, $parsed->bindingFields);
    }

    // Adds a prefix to the route's URI, as Laravel's prefix() does.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function prefix(string $prefix): this {
        $groupPrefix = Str\trim(
            Str\trim_right($prefix, '/').'/'.Str\trim_left($this->prefix, '/'),
            '/',
        );
        if ($groupPrefix !== '') $this->prefix = $groupPrefix;
        $uri = Str\trim_right($prefix, '/').'/'.Str\trim_left($this->uri, '/');
        $parsed = RouteUri::parse($uri !== '/' ? Str\trim($uri, '/') : $uri);
        $this->setParsedUri(new RouteUri(
            $parsed->uri,
            Dict\merge($parsed->bindingFields, $this->pathBindingFields),
        ));
        return $this;
    }

    // Laravel's domain($domain) setter; getDomain() reads it.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function domain(string $domain): this {
        $this->domain = new RouteDomain($domain);
        $this->setParsedUri(new RouteUri($this->uri, $this->pathBindingFields));
        return $this;
    }

    public function methods(): vec<\Hacklar\Method> {
        return $this->methods;
    }

    public function uri(): string {
        return $this->uri;
    }

    public function getDomain(): ?string {
        return $this->domain?->pattern();
    }

    public function matchDomain(string $host): ?dict<string, string> {
        $domain = $this->domain;
        return $domain is null ? dict[] : $domain->match($host);
    }

    public function resolveDomain(dict<string, string> $parameters): ?string {
        return $this->domain?->render($parameters);
    }

    public function getName(): ?string {
        return $this->name;
    }

    public function name(string $name): this {
        $this->name = ($this->name ?? $this->namePrefix).$name;
        return $this;
    }

    public function getAction(): \HackCompat\Handler {
        $action = $this->action;
        return $action is ControllerAction ? $action->handler() : $action;
    }

    public function getControllerClass(): ?classname<nonnull> {
        $action = $this->action;
        return $action is ControllerAction ? $action->controller() : null;
    }

    public function getActionName(): string {
        $controller = $this->getControllerClass();
        return $controller is null
            ? 'Closure'
            : $controller.'@'.$this->getActionMethod();
    }

    public function getActionMethod(): string {
        $action = $this->action;
        return $action is ControllerAction ? $action->method() : 'Closure';
    }

    public function controllerMiddleware(): vec<RouteMiddleware> {
        $action = $this->action;
        if (!($action is ControllerAction)) return vec[];

        $declared = vec[];
        foreach ($action->declaredMiddleware() as $definition) {
            if (!($definition is Middleware)) {
                $declared[] = $definition;
                continue;
            }

            if (
                self::methodExcludedByOptions(
                    $action->method(),
                    shape(
                        'only' => $definition->only,
                        'except' => $definition->except,
                    ),
                )
            ) continue;

            $entries = $definition->middleware;
            $declared = Vec\concat(
                $declared,
                $entries is vec<_> ? $entries : vec[$entries],
            );
        }
        return Vec\concat($declared, $action->middleware());
    }

    public function gatherMiddleware(): vec<RouteMiddleware> {
        return Vec\concat($this->middleware, $this->controllerMiddleware());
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

    public function setWheres(ResourceConstraints $wheres): this {
        $this->wheres = $wheres;
        return $this;
    }

    // The group prefix the route was registered under; its URI already
    // includes it.
    public function getPrefix(): string {
        return $this->prefix;
    }

    public function withGroupPrefix(string $prefix): this {
        $this->prefix = $prefix;
        return $this;
    }

    public function metadata(RouteMetadata $metadata): this {
        $this->metadata = RouteGroup::mergeMetadata($this->metadata, $metadata);
        return $this;
    }

    public function getMetadata(
        ?arraykey $key = null,
        mixed $default = null,
    ): mixed {
        if ($key is null) return $this->metadata;
        if (C\contains_key($this->metadata, $key)) return $this->metadata[$key];
        if ($key is int) return DataPath::defaultValue($default);
        $value = $this->metadata;
        foreach (Str\split($key, '.') as $segment) {
            if (!($value is dict<_, _> || $value is vec<_>))
                return DataPath::defaultValue($default);
            $index = DataPath::key($value, $segment);
            if (!C\contains_key($value, $index))
                return DataPath::defaultValue($default);
            $value = \HH\idx($value, $index);
        }
        return $value;
    }

    public function setMetadata(RouteMetadata $metadata): this {
        $this->metadata = $metadata;
        return $this;
    }

    public function fallback(): this {
        $this->isFallback = true;
        return $this;
    }

    public function setFallback(bool $isFallback): this {
        $this->isFallback = $isFallback;
        return $this;
    }

    // Laravel sets these through the 'http' and 'https' action keys;
    // typed routes use requireHttp and requireHttps instead.
    public function requireHttp(): this {
        $this->requiresHttps = false;
        return $this;
    }

    public function requireHttps(): this {
        $this->requiresHttps = true;
        return $this;
    }

    public function httpOnly(): bool {
        return $this->requiresHttps === false;
    }

    public function httpsOnly(): bool {
        return $this->secure();
    }

    public function secure(): bool {
        return $this->requiresHttps === true;
    }

    // Laravel's SchemeValidator.
    public function matchesScheme(bool $secure): bool {
        $required = $this->requiresHttps;
        return $required is null || $required === $secure;
    }

    // Defaults fill parameters the URI left out, as Laravel's
    // RouteParameterBinder::replaceDefaults does.
    public function bind(dict<string, string> $parameters): this {
        $this->originalParameters = $parameters;
        $bound = dict[];
        foreach ($parameters as $key => $value)
            $bound[$key] = $value;
        foreach ($this->defaults as $key => $value) {
            if (($bound[$key] ?? null) is null) $bound[$key] = $value;
        }
        $this->parameters = $bound;
        return $this;
    }

    public function defaults(string $key, mixed $value): this {
        $this->defaults[$key] = $value;
        return $this;
    }

    public function setDefaults(dict<string, mixed> $defaults): this {
        $this->defaults = $defaults;
        return $this;
    }

    public function getDefaults(): dict<string, mixed> {
        return $this->defaults;
    }

    public function hasParameters(): bool {
        return $this->parameters is nonnull;
    }

    public function hasParameter(string $name): bool {
        $parameters = $this->parameters;
        return $parameters is nonnull && C\contains_key($parameters, $name);
    }

    public function forgetParameter(string $name): void {
        $parameters = $this->parameters();
        unset($parameters[$name]);
        $this->parameters = $parameters;
    }

    public function parametersWithoutNulls(): dict<string, mixed> {
        return Dict\filter($this->parameters(), $value ==> $value is nonnull);
    }

    public function getOptionalParameterNames(): vec<string> {
        return Vec\filter(
            $this->pathParameterNames(),
            $name ==> Str\contains($this->uri, '{'.$name.'?}'),
        );
    }

    public function named(string ...$patterns): bool {
        $name = $this->name;
        if ($name is null) return false;
        foreach ($patterns as $pattern) {
            if ($pattern === $name) return true;
            $regex =
                Str\replace(\preg_quote($pattern, '#') as string, '\\*', '.*');
            if (\preg_match('#^'.$regex.'\\z#su', $name) === 1) return true;
        }
        return false;
    }

    public function isControllerAction(): bool {
        return $this->action is ControllerAction;
    }

    public function getControllerMethod(): string {
        return $this->getActionMethod();
    }

    public function parameterNames(): vec<string> {
        return Vec\concat(
            Vec\keys($this->domain?->bindingFields() ?? dict[]),
            $this->pathParameterNames(),
        );
    }

    private function pathParameterNames(): vec<string> {
        $names = vec[];
        foreach (Str\split($this->uri, '/') as $part) {
            if (!Str\starts_with($part, '{') || !Str\ends_with($part, '}'))
                continue;
            $suffix = Str\ends_with($part, '...}')
                ? 4
                : (Str\ends_with($part, '?}') ? 2 : 1);
            $names[] = Str\slice($part, 1, Str\length($part) - 1 - $suffix);
        }
        return $names;
    }

    public function bindModels(
        dict<string, RouteModelBinding> $bindings,
    ): this {
        $this->modelBindings = $bindings;
        return $this;
    }

    public function modelBindings(): dict<string, RouteModelBinding> {
        return $this->modelBindings;
    }

    public function bindingFieldFor(string $parameter): ?string {
        return $this->bindingFields[$parameter] ?? null;
    }

    public function bindingFields(): dict<string, ?string> {
        return $this->bindingFields;
    }

    public function setBindingFields(
        dict<string, ?string> $bindingFields,
    ): this {
        $this->bindingFields = $bindingFields;
        return $this;
    }

    public function scopeBindings(): this {
        $this->scopeBindings = true;
        return $this;
    }

    public function withoutScopedBindings(): this {
        $this->scopeBindings = false;
        return $this;
    }

    public function enforcesScopedBindings(): bool {
        return $this->scopeBindings === true;
    }

    public function preventsScopedBindings(): bool {
        return $this->scopeBindings === false;
    }

    public function parentOfParameter(string $name): mixed {
        $parent = null;
        foreach ($this->parameters() as $parameter => $value) {
            if ($parameter === $name) return $parent;
            $parent = $value;
        }
        return null;
    }

    public function missing(MissingRouteModelHandler $handler): this {
        $this->missing = $handler;
        return $this;
    }

    public function getMissing(): ?MissingRouteModelHandler {
        return $this->missing;
    }

    public function block(
        ?int $lockSeconds = 10,
        ?int $waitSeconds = 10,
    ): this {
        invariant(
            $lockSeconds is null || $lockSeconds > 0,
            'Expected a positive session lock lifetime',
        );
        invariant(
            $waitSeconds is null || $waitSeconds >= 0,
            'Expected a nonnegative session lock wait',
        );
        $this->lockSeconds = $lockSeconds;
        $this->waitSeconds = $waitSeconds;
        return $this;
    }

    public function withoutBlocking(): this {
        return $this->block(null, null);
    }

    public function locksFor(): ?int {
        return $this->lockSeconds;
    }

    public function waitsFor(): ?int {
        return $this->waitSeconds;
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

    public function withPrecognitiveAction(\HackCompat\Handler $action): this {
        $this->precognitiveAction = $action;
        return $this;
    }

    public function setRouter(Router $router): this {
        $this->router = $router;
        return $this;
    }

    // Laravel's SubstituteBindings middleware: explicit bindings, then
    // implicit ones, with the route's missing handler for absent models.
    public async function run(Request $request): Awaitable<Response> {
        // Only a matched route has parameters to substitute.
        $router = $this->hasParameters() ? $this->router : null;
        if ($router is nonnull || !C\is_empty($this->modelBindings)) {
            try {
                if ($router is nonnull)
                    await $router->substituteBindings($this);
                if (!C\is_empty($this->modelBindings))
                    await ImplicitRouteBinding::resolveForRoute($this);
            } catch (ModelNotFoundException $error) {
                $missing = $this->getMissing();
                if ($missing is null) throw $error;
                return await $missing($request, $error);
            }
        }

        if ($request->isPrecognitive()) {
            $preview = $this->precognitiveAction;
            if ($preview is nonnull) return await $preview($request);
            return Precognition::success();
        }
        $action = $this->getAction();
        return await $action($request);
    }
}
