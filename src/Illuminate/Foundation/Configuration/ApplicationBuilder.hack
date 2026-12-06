namespace Illuminate\Foundation\Configuration;

use namespace HH\Lib\Str;

use type \Illuminate\Container\Container;
use type \Illuminate\Foundation\Application;
use type \Illuminate\Http\Middleware\HandleCors;
use type \Illuminate\Routing\{RouteFileLoader, RouteFileLoaders, Router};
use type \Illuminate\Support\ServiceProvider;
use type \Lara\{MiddlewareEntry, MiddlewareReference, Telemetry};

type RouteFileConfiguration = shape(
    ?'web' => RouteFileLoaders,
    ?'api' => RouteFileLoaders,
    ?'api_prefix' => string,
    ?'then' => RouteFileLoader,
);

final class ApplicationBuilder {
    public function __construct(private Application $app) {}

    public function withProviders(
        vec<class<ServiceProvider>> $providers = vec[],
    ): this {
        $this->app->configureProviders($providers);
        return $this;
    }

    public function withDeferredProvider(
        class<ServiceProvider> $provider,
        vec<class<nonnull>> $services,
    ): this {
        $this->app->addDeferredServices($provider, $services);
        return $this;
    }

    public function withServices((function(Container): void) $register): this {
        $this->app->withServices($register);
        return $this;
    }

    public function withRouting(
        ?RouteFileLoader $using = null,
        RouteFileConfiguration $configuration = shape(),
    ): this {
        if ($using is nonnull) $this->app->withRouting($using);
        $this->app->withRouteFiles($this->buildRoutingCallback($configuration));
        return $this;
    }

    protected function buildRoutingCallback(
        RouteFileConfiguration $configuration,
    ): vec<RouteFileLoader> {
        $web = $configuration['web'] ?? null;
        $api = $configuration['api'] ?? null;
        $then = $configuration['then'] ?? null;
        $apiPath = Str\trim($configuration['api_prefix'] ?? 'api', '/');
        $files = vec[];
        foreach (dict['api' => $api, 'web' => $web] as $group => $loaders) {
            if ($loaders is null) continue;
            $prefix = $group === 'api' && $apiPath !== '' ? '/'.$apiPath : '';
            foreach ($loaders is vec<_> ? $loaders : vec[$loaders] as $loader) {
                $files[] = (Router $router, Container $services) ==> {
                    if (!$router->hasMiddlewareGroup($group))
                        $router->middlewareGroup($group, vec[]);
                    $router->group(
                        $prefix,
                        '',
                        vec[MiddlewareReference::group($group)],
                        $routes ==> $loader($routes, $services),
                    );
                };
            }
        }
        if ($then is nonnull) $files[] = $then;
        return $files;
    }

    public function withMiddleware(MiddlewareEntry $middleware): this {
        $this->app->withMiddleware($middleware);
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

    public function withCors(HandleCors $cors): this {
        $this->app->withCors($cors);
        return $this;
    }

    public function withTelemetry(Telemetry $telemetry): this {
        $this->app->withTelemetry($telemetry);
        return $this;
    }

    public function create(): Application {
        return $this->app;
    }
}
