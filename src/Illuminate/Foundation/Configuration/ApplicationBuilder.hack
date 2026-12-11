namespace Illuminate\Foundation\Configuration;

use namespace HH\Lib\{C, Regex, Str, Vec};

use type Illuminate\Container\Container;
use type Illuminate\Contracts\Foundation\MaintenanceMode;
use type Illuminate\Foundation\{Application, PackageManifest};
use type Illuminate\Console\CommandRouteLoaders;
use type Illuminate\Foundation\Http\HealthCheck;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Http\Middleware\HandleCors;
use type Illuminate\Routing\{RouteFileLoader, RouteFileLoaders, Router};
use type Illuminate\Support\ServiceProvider;
use type Hacklar\{HttpLifecycleEvents, MiddlewareReference, Telemetry};
use type HackCompat\{MiddlewareEntry};

type RouteFileConfiguration = shape(
    ?'web' => RouteFileLoaders,
    ?'api' => RouteFileLoaders,
    ?'api_prefix' => string,
    ?'health' => string,
    ?'commands' => CommandRouteLoaders,
    ?'then' => RouteFileLoader,
);

final class ApplicationBuilder {
    // Laravel's withMiddleware() starts from redirectGuestsTo(route('login'));
    // every configured application does so here. Without a login route
    // guests get Laravel's empty 401 rather than a RouteNotFoundException.
    private bool $prefersJson = false;

    public function __construct(private Application $app) {
        \Illuminate\Auth\Middleware\Authenticate::redirectUsing(
            $_ ==> $app->router()->has('login') ? $app->route('login') : null,
        );
    }

    public function withProviders(
        vec<class<ServiceProvider>> $providers = vec[],
    ): this {
        $this->app->configureProviders($providers);
        return $this;
    }

    public function withProviderManifestCache(string $path): this {
        $this->app->configureProviderManifestCache($path);
        return $this;
    }

    public function withPackageManifest(PackageManifest $manifest): this {
        $this->app->configurePackageProviders($manifest->providers());
        $this->app->instance<PackageManifest>($manifest);
        return $this;
    }

    public function withDeferredProvider(
        class<ServiceProvider> $provider,
        vec<class<nonnull>> $services,
    ): this {
        $this->app->addDeferredServices($provider, $services);
        return $this;
    }

    public function withServices((function(Container): mixed) $register): this {
        $this->app->withServices($register);
        return $this;
    }

    public function withRouting(
        ?RouteFileLoader $using = null,
        RouteFileConfiguration $configuration = shape(),
    ): this {
        $files = $this->buildRoutingCallback($configuration);
        if ($using is nonnull) $this->app->withRouting($using);
        $this->app->withRouteFiles($files);
        $commands = $configuration['commands'] ?? null;
        if ($commands is nonnull) $this->withCommands($commands);
        return $this;
    }

    protected function buildRoutingCallback(
        RouteFileConfiguration $configuration,
    ): vec<RouteFileLoader> {
        $apiPath = Str\trim($configuration['api_prefix'] ?? 'api', '/');
        $files = self::groupedRouteFiles(
            $configuration['api'] ?? null,
            'api',
            $apiPath === '' ? '' : '/'.$apiPath,
        );
        $health = $configuration['health'] ?? null;
        if ($health is nonnull) {
            invariant(
                Str\starts_with($health, '/') &&
                    !Regex\matches($health, re'/[\x00-\x20\x5c\x7f{}?*#]/'),
                'Health route requires a literal absolute path',
            );
            $files[] = (Router $router, Container $services) ==> {
                $check = new HealthCheck(
                    $services->get<HttpLifecycleEvents>(),
                    $this->app->errors,
                );
                $router->get(
                    $health,
                    (Request $request) ==> $check->handle($request),
                );
                $this->app->exemptHealthPath($health);
            };
        }
        $files = Vec\concat(
            $files,
            self::groupedRouteFiles($configuration['web'] ?? null, 'web', ''),
        );
        $then = $configuration['then'] ?? null;
        if ($then is nonnull) $files[] = $then;
        return $files;
    }

    private static function groupedRouteFiles(
        ?RouteFileLoaders $loaders,
        string $group,
        string $prefix,
    ): vec<RouteFileLoader> {
        if ($loaders is null) return vec[];
        return Vec\map(
            $loaders is vec<_> ? $loaders : vec[$loaders],
            $loader ==> (Router $router, Container $services) ==> {
                if (!$router->hasMiddlewareGroup($group))
                    $router->middlewareGroup($group, vec[]);
                $router->group(
                    shape(
                        'prefix' => $prefix,
                        'middleware' => vec[MiddlewareReference::group($group)],
                    ),
                    $routes ==> $loader($routes, $services),
                );
            },
        );
    }

    public function withCommands(CommandRouteLoaders $commands): this {
        $this->app->withCommandRouteFiles(
            $commands is vec<_> ? $commands : vec[$commands],
        );
        return $this;
    }

    public function withMaintenance((function(): ?Response) $response): this {
        $this->app->configureMaintenance($response);
        return $this;
    }

    public function withMaintenanceMode(
        MaintenanceMode $mode,
        vec<string> $except = vec[],
    ): this {
        $this->app->configureMaintenanceMode($mode, $except);
        return $this;
    }

    public function withMiddleware(MiddlewareEntry $callback): this {
        $this->app->withMiddleware($callback);
        return $this;
    }

    public function withMiddlewareConfiguration(
        (function(
            \Illuminate\Foundation\Configuration\Middleware,
        ): void) $configure,
    ): this {
        $this->app->configureMiddleware($configure);
        return $this;
    }

    // Register the application's exception handling callbacks.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withExceptions(
        ?(function(Exceptions): void) $using = null,
    ): this {
        if ($using is nonnull) $using(new Exceptions($this->app->errors));
        return $this;
    }

    // Globally prefer JSON responses when the incoming Accept header is
    // broad: once booted, PrefersJsonResponses runs before every other
    // global middleware.
    // Laravel's kernel skips a middleware class it already has; middleware
    // here are closures, so the builder registers the middleware once.
    public function prefersJsonResponses(bool $prefer = true): this {
        if (!$prefer || $this->prefersJson) return $this;
        $this->prefersJson = true;
        $this->app->booted(
            $app ==> {
                $middleware =
                    new \Illuminate\Http\Middleware\PrefersJsonResponses();
                (new \Illuminate\Foundation\Http\Kernel($app))
                    ->prependMiddleware(
                        ($request, $next) ==>
                            $middleware->handle($request, $next),
                    );
            },
        );
        return $this;
    }

    public function withCors(HandleCors $cors): this {
        $this->app->withCors($cors);
        return $this;
    }

    public function withTelemetry(\Laravel\Tracing\Telemetry $telemetry): this {
        $this->app->withTelemetry($telemetry);
        return $this;
    }

    // Register the broadcasting routes and the application's channels once
    // the application is booted. Laravel requires a channels file; Hack
    // applications pass the function that registers their channels.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withBroadcasting(
        (function(\Illuminate\Broadcasting\BroadcastManager): void) $channels,
        ?\Illuminate\Routing\RouteGroupAttributes $attributes = null,
    ): this {
        $this->app->booted($app ==> {
            $manager = $app->get<\Illuminate\Broadcasting\BroadcastManager>();
            $manager->routes($attributes, $app->router());
            $channels($manager);
        });
        return $this;
    }

    // Register the scheduled tasks for the application: the callback runs
    // once for each schedule the container resolves.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withSchedule(
        (function(\Illuminate\Console\Scheduling\Schedule): void) $callback,
    ): this {
        $scheduled = new \HH\Lib\Ref(keyset<string>[]);
        $this->app->afterResolving<\Illuminate\Console\Scheduling\Schedule>(
            ($schedule, $_) ==> {
                $id = \spl_object_hash($schedule) as string;
                if (C\contains_key($scheduled->value, $id)) return;
                $scheduled->value[] = $id;
                $callback($schedule);
            },
        );
        return $this;
    }

    // Register a callback to be invoked when the application's service
    // providers are registered.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function registered((function(Application): void) $callback): this {
        $this->app->registered($callback);
        return $this;
    }

    // Register a callback to be invoked when the application is booting.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function booting((function(Application): void) $callback): this {
        $this->app->booting($callback);
        return $this;
    }

    // Register a callback to be invoked when the application is booted.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function booted((function(Application): void) $callback): this {
        $this->app->booted($callback);
        return $this;
    }

    public function create(): Application {
        return $this->app;
    }
}
