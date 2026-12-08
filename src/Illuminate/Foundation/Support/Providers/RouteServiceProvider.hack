namespace Illuminate\Foundation\Support\Providers;

use type Illuminate\Routing\Router;

type RouteLoader = (function(Router): void);

/**
 * Laravel's application RouteServiceProvider: loads the application's
 * routes once the providers have booted, from routes(), the global
 * loadRoutesUsing() callback, or the subclass's map(). Callbacks take the
 * router, where Laravel calls them through the container; the provider
 * does not forward unknown calls to the router (Laravel's __call), so
 * subclasses use router(). Route caching is not ported, so cached-route
 * loading runs only through loadCachedRoutesUsing() when the application
 * reports cached routes; Laravel's root controller namespace is left out,
 * as Hack routes name their handlers directly.
 */
/* HAKANA_IGNORE[UnusedClass] Applications extend it. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Applications extend it with their routes. */
class RouteServiceProvider extends \Illuminate\Support\ServiceProvider {
    // The callback that should be used to load the application's routes.
    protected ?RouteLoader $loadRoutesUsing = null;

    // The global callback that should be used to load the application's routes.
    protected static ?RouteLoader $alwaysLoadRoutesUsing = null;

    // The callback that should be used to load the application's cached routes.
    protected static ?RouteLoader $alwaysLoadCachedRoutesUsing = null;

    // Register any application services.
    <<__Override>>
    public function register(): void {
        $this->booted(() ==> {
            if ($this->routesAreCached()) {
                $this->loadCachedRoutes();
            } else {
                $this->loadRoutes();
            }
        });
    }

    // Register the callback that will be used to load the application's routes.
    protected function routes(RouteLoader $routesCallback): this {
        $this->loadRoutesUsing = $routesCallback;
        return $this;
    }

    // Register the callback that will be used to load the application's routes.
    public static function loadRoutesUsing(?RouteLoader $routesCallback): void {
        self::$alwaysLoadRoutesUsing = $routesCallback;
    }

    // Register the callback that will be used to load the application's cached routes.
    public static function loadCachedRoutesUsing(
        ?RouteLoader $routesCallback,
    ): void {
        self::$alwaysLoadCachedRoutesUsing = $routesCallback;
    }

    // Determine if the application routes are cached.
    protected function routesAreCached(): bool {
        return $this->app->routesAreCached() &&
            self::$alwaysLoadCachedRoutesUsing is nonnull;
    }

    // Load the cached routes for the application.
    protected function loadCachedRoutes(): void {
        $callback = self::$alwaysLoadCachedRoutesUsing;
        if ($callback is nonnull) $callback($this->router());
    }

    // Load the application routes.
    protected function loadRoutes(): void {
        $always = self::$alwaysLoadRoutesUsing;
        if ($always is nonnull) $always($this->router());

        $routes = $this->loadRoutesUsing;
        if ($routes is nonnull) {
            $routes($this->router());
        } else {
            $this->map($this->router());
        }
    }

    // Define the application's routes; Laravel calls map() when defined.
    protected function map(Router $_router): void {}

    // The application's router.
    protected function router(): Router {
        return $this->app->router();
    }

    private static function flushState(): void {
        self::$alwaysLoadRoutesUsing = null;
        self::$alwaysLoadCachedRoutesUsing = null;
    }
}
