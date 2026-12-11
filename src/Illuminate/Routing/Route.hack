namespace Illuminate\Routing;

use namespace HH\Lib\{C, Dict, Regex, Str, Vec};
use type Hacklar\{ControllerAction, DataPath, RouteDomain, RouteModelBinding};
use type Illuminate\Database\Eloquent\ModelNotFoundException;
use type Illuminate\Foundation\Precognition;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Controllers\Middleware;
use type Illuminate\Routing\Matching\{
    HostValidator,
    MethodValidator,
    SchemeValidator,
    UriValidator,
    ValidatorInterface,
};
use type Hacklar\MiddlewareReference;
use type HackCompat\Http\RoutePath;
use type Illuminate\Routing\Attributes\Controllers\{
    Authorize as AuthorizeAttribute,
    Middleware as MiddlewareAttribute,
    WithoutMiddleware,
};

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
    private ?nonnull $controller = null;
    private bool $bindingsSubstituted = false;
    private ?Contracts\ControllerDispatcher $controllerDispatcher = null;
    private ?Contracts\CallableDispatcher $callableDispatcher = null;
    private bool $withTrashed = false;
    private ?\Illuminate\Container\Container $container = null;
    // The validators used by the routes, as Laravel's static $validators.
    public static ?vec<ValidatorInterface> $validators = null;

    public function __construct(
        private vec<\Hacklar\Method> $methods,
        RouteUriInput $uri,
        private RouteHandler $action,
        private vec<RouteMiddleware> $middleware = vec[],
        private string $namePrefix = '',
        private ?string $name = null,
        private ?RouteDomain $domain = null,
    ) {
        // As in Laravel, a GET route also answers HEAD.
        if (
            C\contains($this->methods, \Hacklar\Method::GET) &&
            !C\contains($this->methods, \Hacklar\Method::HEAD)
        ) $this->methods[] = \Hacklar\Method::HEAD;
        $this->uri = '';
        $this->bindingFields = dict[];
        $this->setParsedUri($uri is string ? RouteUri::parse($uri) : $uri);
    }

    // Laravel's setUri: the URI and the binding fields it declares.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function setUri(string $uri): this {
        $this->parseUri($uri);
        return $this;
    }

    // Parse the route URI and normalize / store any implicit binding
    // fields, returning the URI.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected function parseUri(string $uri): string {
        $this->setParsedUri(RouteUri::parse($uri));
        return $this->uri;
    }

    // Laravel's parseWhere: one constraint as a constraint map.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function parseWhere(
        string $name,
        (function(string): bool) $expression,
    ): ResourceConstraints {
        return dict[$name => $expression];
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
    public function prefix(?string $prefix): this {
        $prefix ??= '';
        $this->updatePrefixOnAction($prefix);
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

    private function matchDomain(string $host): ?dict<string, string> {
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

    // Laravel's controllerMiddleware(): the HasMiddleware declarations or
    // the controller instance's middleware, then the attribute middleware.
    // The per-method middleware ControllerActions takes comes last.
    public function controllerMiddleware(): vec<RouteMiddleware> {
        $action = $this->action;
        if (!($action is ControllerAction)) return vec[];

        $method = $action->method();
        $attributes = Vec\map(
            $action->attributeMiddleware(),
            $name ==> $this->middlewareReference($name),
        );
        if ($action->hasStaticMiddleware()) {
            $provided = Vec\concat(
                $this->staticallyProvidedControllerMiddleware($action, $method),
                $attributes,
            );
        } else if (\is_a($action->controller(), nameof Controller, true)) {
            $controller = $this->getController();
            $provided = Vec\concat(
                $controller is null
                    ? vec[]
                    : $this->controllerDispatcher()
                        ->getMiddleware($controller, $method),
                $attributes,
            );
        } else {
            $provided = $attributes;
        }
        return Vec\concat($provided, $action->middleware());
    }

    protected function staticallyProvidedControllerMiddleware(
        ControllerAction $action,
        string $method,
    ): vec<RouteMiddleware> {
        $declared = vec[];
        foreach ($action->declaredMiddleware() as $definition) {
            if (!($definition is Middleware)) {
                $declared[] = $definition;
                continue;
            }

            if (
                self::methodExcludedByOptions(
                    $method,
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
        return $declared;
    }

    // Laravel's excludedControllerMiddleware(): the WithoutMiddleware
    // attributes of the controller and method.
    public function excludedControllerMiddleware(): vec<RouteMiddleware> {
        $action = $this->action;
        if (!($action is ControllerAction)) return vec[];
        return Vec\map(
            $action->attributeExclusions(),
            $name ==> $this->middlewareReference($name),
        );
    }

    // An attribute's middleware name: a group when the router has one by
    // that name, otherwise an alias, as Laravel's MiddlewareNameResolver
    // decides.
    private function middlewareReference(string $name): MiddlewareReference {
        return $this->router?->hasMiddlewareGroup($name) ?? false
            ? MiddlewareReference::group($name)
            : MiddlewareReference::alias($name);
    }

    // The controller attributes' middleware for the method, read when a
    // ControllerAction is registered: the parent classes' first, then the
    // class's, then the method's.
    public static function attributeProvidedControllerMiddleware(
        classname<nonnull> $class,
        string $method,
    ): vec<string> {
        $targets = self::controllerAttributeTargets($class, $method);
        if ($targets is null) return vec[];
        list($classes, $reflectionMethod) = $targets;
        $attributes = vec[];
        foreach ($classes as $reflection) {
            $attributes[] =
                $reflection->getAttributeClass(MiddlewareAttribute::class);
            $attributes[] =
                $reflection->getAttributeClass(AuthorizeAttribute::class);
        }
        $attributes[] =
            $reflectionMethod->getAttributeClass(MiddlewareAttribute::class);
        $attributes[] =
            $reflectionMethod->getAttributeClass(AuthorizeAttribute::class);
        $names = vec[];
        foreach (Vec\filter_nulls($attributes) as $attribute) {
            if (
                !self::methodExcludedByOptions(
                    $method,
                    shape(
                        'only' => $attribute->only,
                        'except' => $attribute->except,
                    ),
                )
            ) $names = Vec\concat($names, $attribute->middleware);
        }
        return $names;
    }

    public static function attributeProvidedControllerMiddlewareExclusions(
        classname<nonnull> $class,
        string $method,
    ): vec<string> {
        $targets = self::controllerAttributeTargets($class, $method);
        if ($targets is null) return vec[];
        list($classes, $reflectionMethod) = $targets;
        $attributes = vec[];
        foreach ($classes as $reflection)
            $attributes[] =
                $reflection->getAttributeClass(WithoutMiddleware::class);
        $attributes[] =
            $reflectionMethod->getAttributeClass(WithoutMiddleware::class);
        $names = vec[];
        foreach (Vec\filter_nulls($attributes) as $attribute) {
            if (
                !self::methodExcludedByOptions(
                    $method,
                    shape(
                        'only' => $attribute->only,
                        'except' => $attribute->except,
                    ),
                )
            ) $names = Vec\concat($names, $attribute->middleware);
        }
        return $names;
    }

    // The class, its parents (outermost first) and the method; as in
    // Laravel, a method the class does not have reads no attributes. An
    // invokable controller's __invoke action is its invoke() method.
    private static function controllerAttributeTargets(
        classname<nonnull> $class,
        string $method,
    ): ?(vec<\ReflectionClass>, \ReflectionMethod) {
        if (!\class_exists($class)) return null;
        $reflection = new \ReflectionClass(\HH\classname_to_class($class));
        $name = $method === '__invoke' ? 'invoke' : $method;
        if (!$reflection->hasMethod($name)) return null;
        $classes = vec[];
        $current = $reflection;
        while ($current is \ReflectionClass) {
            $classes[] = $current;
            $current = $current->getParentClass();
        }
        return tuple(Vec\reverse($classes), $reflection->getMethod($name));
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
        return Vec\concat(
            $this->excludedMiddleware,
            $this->excludedControllerMiddleware(),
        );
    }

    <<__Override>>
    public function where(ResourceConstraints $name): this {
        $this->wheres = Dict\merge($this->wheres, $name);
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

    public function matchesScheme(bool $secure): bool {
        $required = $this->requiresHttps;
        return $required is null || $required === $secure;
    }

    // Determine if the route matches a given request.
    public function matches(
        Request $request,
        bool $includingMethod = true,
    ): bool {
        foreach (self::getValidators() as $validator) {
            if (!$includingMethod && $validator is MethodValidator) continue;
            if (!$validator->matches($this, $request)) return false;
        }
        return true;
    }

    // Get the route validators for the instance.
    public static function getValidators(): vec<ValidatorInterface> {
        $validators = self::$validators;
        if ($validators is nonnull) return $validators;
        // To match the route, we will use a chain of responsibility pattern with the
        // validator implementations. We will spin through each one making sure it
        // passes and then we will know if the route as a whole matches request.
        $validators = vec[
            new UriValidator(),
            new MethodValidator(),
            new SchemeValidator(),
            new HostValidator(),
        ];
        self::$validators = $validators;
        return $validators;
    }

    // The path parameters when the path matches the URI and the where()
    // constraints; Laravel matches the compiled path regex.
    public function matchUri(string $path): ?dict<string, string> {
        $parameters = $this->isFallback &&
            Str\ends_with($this->uri, '/{fallbackPlaceholder...}')
            ? RoutePath::matchFallback($this->uri, $path)
            : RoutePath::match($this->uri, $path);
        return $parameters is nonnull && $this->allowsParameters($parameters)
            ? $parameters
            : null;
    }

    // The host parameters when the host matches the domain and the where()
    // constraints; Laravel matches the compiled host regex.
    public function matchHost(string $host): ?dict<string, string> {
        $parameters = $this->matchDomain($host);
        return $parameters is nonnull && $this->allowsParameters($parameters)
            ? $parameters
            : null;
    }

    private function allowsParameters(dict<string, string> $parameters): bool {
        foreach ($this->wheres as $key => $allows) {
            $value = $parameters[$key] ?? null;
            if ($value is nonnull && !$allows($value)) return false;
        }
        return true;
    }

    // Bind the route to a request. Defaults fill parameters the URI left
    // out (RouteParameterBinder::replaceDefaults); the original parameters
    // are the matched strings, before defaults.
    public function bind(Request $request): this {
        $binder = new RouteParameterBinder($this);
        $parameters = $binder->matchedParameters($request);
        $this->originalParameters = $parameters;
        $this->parameters = $binder->replaceDefaults($parameters);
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

    public function controllerAction(): ?ControllerAction {
        $action = $this->action;
        return $action is ControllerAction ? $action : null;
    }

    // Get the controller instance for the route, made once per route.
    public function getController(): ?nonnull {
        $action = $this->action;
        if (!($action is ControllerAction)) return null;
        $this->controller ??= $action->resolve();
        return $this->controller;
    }

    // Flush the cached controller instance on the route.
    public function flushController(): void {
        $this->controller = null;
    }

    public function controllerDispatcher(): Contracts\ControllerDispatcher {
        $this->controllerDispatcher ??=
            $this->router?->controllerDispatcher() ??
            new ControllerDispatcher();
        return $this->controllerDispatcher;
    }

    private function callableDispatcher(): Contracts\CallableDispatcher {
        $this->callableDispatcher ??=
            $this->router?->callableDispatcher() ?? new CallableDispatcher();
        return $this->callableDispatcher;
    }

    protected function getControllerMethod(): string {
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
            if (
                !Str\starts_with($part, '{') ||
                !Str\ends_with($part, '}') ||
                Str\search_last($part, '{') !== 0
            ) {
                // A segment mixing text and parameters, such as "{id}.{ext}".
                foreach (
                    Regex\every_match($part, re"/\{(\w+)\??\}/") as $match
                ) {
                    $names[] = $match[1];
                }
                continue;
            }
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

    public function parentOfParameter(string $parameter): mixed {
        $parent = null;
        foreach ($this->parameters() as $key => $value) {
            if ($key === $parameter) return $parent;
            $parent = $value;
        }
        return null;
    }

    public function missing(MissingRouteModelHandler $missing): this {
        $this->missing = $missing;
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

    // Laravel's setAction: replaces the route's action.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function setAction(RouteHandler $action): this {
        $this->action = $action;
        $this->controller = null;
        return $this;
    }

    // Laravel's uses($action): sets the handler, resolving a method name
    // against the router's group controller as the router does.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function uses(RouteHandlerInput $action): this {
        return $this->setAction($this->parseAction($action));
    }

    // Laravel's parseAction: a handler is used as is; a method name needs
    // the router's group controller.
    protected function parseAction(RouteHandlerInput $action): RouteHandler {
        $group = C\last($this->router?->getGroupStack() ?? vec[]);
        return RouteAction::parse($action, $group['controller'] ?? null);
    }

    // Laravel's parseControllerCallback: the controller class and method,
    // as written in "Class@method".
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function parseControllerCallback(): (string, string) {
        $action = $this->action;
        return $action is ControllerAction
            ? tuple((string)$action->controller(), $action->method())
            : tuple('Closure', 'Closure');
    }

    // Laravel's withTrashed: whether implicit bindings include soft
    // deleted models. Binding resolvers are closures here, so they read
    // allowsTrashedBindings() from the request's route.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function withTrashed(bool $withTrashed = true): this {
        $this->withTrashed = $withTrashed;
        return $this;
    }

    public function allowsTrashedBindings(): bool {
        return $this->withTrashed;
    }

    // Laravel's can($ability, $models): adds the authorization middleware.
    // Laravel names "can:ability,models"; middleware takes no string
    // parameters here, so the Authorize instance, which carries the gate
    // and the gate arguments, is passed.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function can<T>(
        string $ability,
        \Illuminate\Auth\Middleware\Authorize<T> $authorize,
    ): this {
        return $this->middleware($authorize->using($ability));
    }

    // Laravel's setContainer.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function setContainer(\Illuminate\Container\Container $container): this {
        $this->container = $container;
        return $this;
    }

    // Laravel's compileParameterNames: the parameter names in the domain
    // and URI.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function compileParameterNames(): vec<string> {
        return $this->parameterNames();
    }

    // Laravel's updatePrefixOnAction: records the group prefix.
    protected function updatePrefixOnAction(string $prefix): void {
        $prefix = Str\trim(
            Str\trim_right($prefix, '/').'/'.Str\trim_left($this->prefix, '/'),
            '/',
        );
        if ($prefix !== '') $this->prefix = $prefix;
    }

    public function setRouter(Router $router): this {
        $this->router = $router;
        return $this;
    }

    public function getRouter(): ?Router {
        return $this->router;
    }

    public function bindingsSubstituted(): bool {
        return $this->bindingsSubstituted;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function markBindingsSubstituted(): this {
        $this->bindingsSubstituted = true;
        return $this;
    }

    // Run the route action. Laravel substitutes bindings in the
    // SubstituteBindings middleware; here the route also substitutes them
    // before the action when that middleware has not run.
    public async function run(Request $request): Awaitable<Response> {
        if (!$this->bindingsSubstituted && $this->hasParameters()) {
            $missing =
                await \Illuminate\Routing\Middleware\SubstituteBindings::substitute(
                    $this,
                    $request,
                );
            if ($missing is nonnull) return $missing;
        }

        if ($request->isPrecognitive()) {
            $preview = $this->precognitiveAction;
            if ($preview is nonnull) return await $preview($request);
            return await $this->runPrecognitive($request);
        }
        try {
            if ($this->isControllerAction())
                return await $this->runController($request);
            return await $this->runCallable($request);
        } catch (\Illuminate\Http\Exceptions\HttpResponseException $e) {
            return $e->getResponse();
        }
    }

    // A precognitive request without a preview action: Laravel's
    // Precognition dispatchers answer it without running the action.
    private function runPrecognitive(Request $request): Awaitable<Response> {
        if (!$this->isControllerAction())
            return (
                new \Illuminate\Foundation\Routing\PrecognitionCallableDispatcher()
            )->dispatch($this, $request, $this->getAction());
        $controller = $this->getController();
        if ($controller is null)
            return async {
                return Precognition::success();
            };
        return (
            new \Illuminate\Foundation\Routing\PrecognitionControllerDispatcher()
        )->dispatch($this, $request, $controller, $this->getControllerMethod());
    }

    protected function runCallable(Request $request): Awaitable<Response> {
        return $this->callableDispatcher()
            ->dispatch($this, $request, $this->getAction());
    }

    protected function runController(Request $request): Awaitable<Response> {
        $controller = $this->getController();
        $action = $this->action;
        if ($controller is null && $action is ControllerAction)
            return $action->call(null, $request);
        invariant($controller is nonnull, 'Expected a controller action');
        return $this->controllerDispatcher()->dispatch(
            $this,
            $request,
            $controller,
            $this->getControllerMethod(),
        );
    }
}
