namespace Illuminate\Foundation\Configuration;

use type \Illuminate\Container\Container;
use type \Illuminate\Foundation\Application;
use type \Illuminate\Http\Middleware\HandleCors;
use type \Illuminate\Routing\Router;
use type \Illuminate\Support\ServiceProvider;
use type \Lara\{MiddlewareEntry, Telemetry};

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
        (function(Router, Container): void) $using,
    ): this {
        $this->app->withRouting($using);
        return $this;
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
