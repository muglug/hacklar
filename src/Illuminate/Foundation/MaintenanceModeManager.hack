namespace Illuminate\Foundation;

use type Illuminate\Contracts\Foundation\MaintenanceMode;

/**
 * Laravel's maintenance mode manager: the file, array and cache drivers,
 * chosen by app.maintenance.driver (file by default). Drivers are built
 * in createNamedDriver(), as the Support manager has no create*Driver
 * lookup. The file driver keeps its marker in storage/framework, as
 * Laravel's does, and needs the container's Foundation application; the
 * cache driver uses app.maintenance.store, else the default store.
 */
final class MaintenanceModeManager
    extends \Illuminate\Support\Manager<MaintenanceMode> {
    <<__Override>>
    protected function createNamedDriver(string $driver): MaintenanceMode {
        switch ($driver) {
            case 'file':
                return $this->createFileDriver();
            case 'array':
                return $this->createArrayDriver();
            case 'cache':
                return $this->createCacheDriver();
            default:
                return parent::createNamedDriver($driver);
        }
    }

    // Create an instance of the file based maintenance driver.
    protected function createFileDriver(): FileBasedMaintenanceMode {
        return new FileBasedMaintenanceMode(
            $this->container->get<Application>()->storagePath('framework'),
        );
    }

    // Create an instance of the array based maintenance driver.
    protected function createArrayDriver(): ArrayMaintenanceMode {
        return new ArrayMaintenanceMode();
    }

    // Create an instance of the cache based maintenance driver.
    protected function createCacheDriver(): CacheBasedMaintenanceMode {
        $store = $this->config->get('app.maintenance.store');
        if (!($store is string) || $store === '') {
            $default = $this->config->get('cache.default');
            $store = $default is string ? $default : null;
        }
        return new CacheBasedMaintenanceMode(
            $this->container
                ->get<\Illuminate\Cache\CacheManager>()
                ->store($store),
            'illuminate:foundation:down',
        );
    }

    // Get the default driver name.
    <<__Override>>
    public function getDefaultDriver(): string {
        $driver = $this->config->get('app.maintenance.driver', 'file');
        return $driver is string ? $driver : 'file';
    }
}
