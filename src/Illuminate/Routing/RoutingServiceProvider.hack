namespace Illuminate\Routing;

use type Illuminate\Container\Container;
use type Illuminate\Contracts\Routing\{
    ResponseFactory as ResponseFactoryContract,
};
use type Illuminate\Contracts\View\Factory as ViewFactoryContract;
use type Illuminate\Http\Request;
use type Illuminate\Support\ServiceProvider;

/**
 * Laravel's Illuminate\Routing\RoutingServiceProvider.
 *
 * - The router is the application's own (Application::router(), which
 *   withRouting() configures); it is bound here when nothing else bound
 *   one, where Laravel constructs it.
 * - Laravel's "url" binding is not registered: the URL generator is
 *   constructed with the application's origin and signing keys, which the
 *   application binds itself.
 * - The redirector and the response factory hold the current request, and
 *   requests are served concurrently, so they are bound per resolution
 *   (Laravel binds singletons and refreshes the request on them). They
 *   resolve the container's Request, and the URL generator when it is
 *   bound.
 * - The PSR-7 request and response bindings are left out: Hack has no
 *   PSR-7 bridge.
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class RoutingServiceProvider extends ServiceProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->registerRouter();
        $this->registerRedirector();
        $this->registerResponseFactory();
        $this->registerCallableDispatcher();
        $this->registerControllerDispatcher();
    }

    // Register the callable dispatcher.
    protected function registerCallableDispatcher(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Contracts\CallableDispatcher>(
                $container ==> new CallableDispatcher($container),
            );
        });
    }

    // Register the controller dispatcher.
    protected function registerControllerDispatcher(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Contracts\ControllerDispatcher>(
                $container ==> new ControllerDispatcher($container),
            );
        });
    }

    // Register the router instance.
    protected function registerRouter(): void {
        $router = $this->app->router();
        $this->app->withServices($services ==> {
            if (!$services->bound<Router>())
                $services->instance<Router>($router);
        });
    }

    // Register the Redirector service.
    protected function registerRedirector(): void {
        $this->app->withServices($services ==> {
            $services->bind<Redirector>(
                $container ==> new Redirector(
                    // Without a bound request it redirects for the current one.
                    $container->bound<Request>()
                        ? $container->get<Request>()
                        : null,
                    $container->bound<UrlGenerator>()
                        ? $container->get<UrlGenerator>()
                        : null,
                    $container->get<Router>(),
                ),
            );
        });
    }

    // Register the response factory implementation.
    protected function registerResponseFactory(): void {
        $this->app->withServices($services ==> {
            $services->bind<ResponseFactory>(
                $container ==> self::responseFactory($container),
            );
            $services->bind<ResponseFactoryContract>(
                $container ==> $container->get<ResponseFactory>(),
            );
        });
    }

    private static function responseFactory(
        Container $container,
    ): ResponseFactory {
        return new ResponseFactory(
            $container->get<ViewFactoryContract>(),
            $container->get<Redirector>(),
        );
    }
}
