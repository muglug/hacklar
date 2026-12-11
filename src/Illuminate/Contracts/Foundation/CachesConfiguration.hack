namespace Illuminate\Contracts\Foundation;

// Laravel's CachesConfiguration contract, implemented by the application.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract; applications may implement it. */
interface CachesConfiguration {
    // Determine if the application configuration is cached.
    public function configurationIsCached(): bool;

    // Get the path to the configuration cache file.
    public function getCachedConfigPath(): string;

    // Get the path to the cached services.php file: null when the
    // application keeps no provider manifest cache.
    public function getCachedServicesPath(): ?string;
}
