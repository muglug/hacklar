namespace Illuminate\Contracts\Foundation;

// Laravel's CachesRoutes contract, implemented by the application.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract; applications may implement it. */
interface CachesRoutes {
    // Determine if the application routes are cached.
    public function routesAreCached(): bool;

    // Get the path to the routes cache file.
    public function getCachedRoutesPath(): string;
}
