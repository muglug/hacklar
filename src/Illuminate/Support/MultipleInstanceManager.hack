namespace Illuminate\Support;

use namespace HH\Lib\C;
use type Illuminate\Contracts\Container\Container;
use type Illuminate\Contracts\Config\Repository as ConfigRepository;

// An instance's config, with the driver under the manager's driver key.
type InstanceConfig = dict<string, mixed>;

// One instance name or several.
case type InstanceNames = string | vec<string>;

/**
 * Laravel's MultipleInstanceManager, for instances of type TInstance
 * built from named configs.
 *
 * Laravel builds an instance whose driver is "foo" by calling
 * createFooDriver($config) when it exists, found with method_exists(),
 * and forwards other calls to the default instance through __call. Here a
 * subclass overrides createNamedInstance() instead, and callers call
 * instance() and then its method. Custom creators take the container and
 * the config, and are not rebound to the manager. forgetInstance() takes
 * one name or a list, as Laravel's array|string does.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
abstract class MultipleInstanceManager<TInstance as nonnull> {
    protected ConfigRepository $config;

    protected dict<string, TInstance> $instances = dict[];

    protected dict<string, (function(Container, InstanceConfig): TInstance)>
        $customCreators = dict[];

    protected string $driverKey = 'driver';

    public function __construct(protected Container $app) {
        $this->config = $app->bound<ConfigRepository>()
            ? $app->make<ConfigRepository>()
            : new \Illuminate\Config\Repository();
    }

    abstract public function getDefaultInstance(): string;

    abstract public function setDefaultInstance(string $name): void;

    abstract public function getInstanceConfig(string $name): ?InstanceConfig;

    public function instance(?string $name = null): TInstance {
        $name =
            $name is null || $name === '' ? $this->getDefaultInstance() : $name;
        $instance = $this->get($name);
        $this->instances[$name] = $instance;
        return $instance;
    }

    protected function get(string $name): TInstance {
        return $this->instances[$name] ?? $this->resolve($name);
    }

    protected function resolve(string $name): TInstance {
        $config = $this->getInstanceConfig($name);
        if ($config is null)
            throw new \InvalidArgumentException(
                'Instance ['.$name.'] is not defined.',
            );
        if (!C\contains_key($config, $this->driverKey))
            throw new \RuntimeException(
                'Instance ['.$name.'] does not specify a '.$this->driverKey.'.',
            );
        $driverName = (string)$config[$this->driverKey];
        if (C\contains_key($this->customCreators, $driverName))
            return $this->callCustomCreator($config);
        return $this->createNamedInstance($driverName, $config);
    }

    // Laravel's create{Driver}{DriverKey}($config) lookup: build an
    // instance of the named driver, or throw for one not supported.
    protected function createNamedInstance(
        string $driver,
        InstanceConfig $_config,
    ): TInstance {
        throw new \InvalidArgumentException(
            'Instance '.$this->driverKey.' ['.$driver.'] is not supported.',
        );
    }

    protected function callCustomCreator(InstanceConfig $config): TInstance {
        return $this->customCreators[(string)$config[$this->driverKey]](
            $this->app,
            $config,
        );
    }

    public function forgetInstance(?InstanceNames $name = null): this {
        $name ??= $this->getDefaultInstance();
        foreach ($name is string ? vec[$name] : $name as $instanceName)
            unset($this->instances[$instanceName]);
        return $this;
    }

    public function purge(?string $name = null): void {
        $name ??= $this->getDefaultInstance();
        unset($this->instances[$name]);
    }

    public function extend(
        string $name,
        (function(Container, InstanceConfig): TInstance) $callback,
    ): this {
        $this->customCreators[$name] = $callback;
        return $this;
    }

    public function setApplication(Container $app): this {
        $this->app = $app;
        return $this;
    }
}
