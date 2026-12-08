namespace Illuminate\Support;

use type Illuminate\Contracts\Container\Container;
use type Illuminate\Contracts\Config\Repository as ConfigRepository;

/**
 * Laravel's driver manager base, for drivers of type TDriver.
 *
 * Laravel creates a driver named "foo" by calling createFooDriver() when it
 * exists, found with method_exists(), and forwards other calls to the
 * default driver through __call. Neither is done here: a subclass
 * overrides createNamedDriver() to build its drivers, and callers call
 * driver() and then the driver's method. Custom creators are not rebound
 * to the manager (Laravel's RebindsCallbacksToSelf); they take the
 * container. The config is the container's config repository, or an
 * empty one when none is bound.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
abstract class Manager<TDriver as nonnull> {
    protected ConfigRepository $config;

    protected dict<string, (function(Container): TDriver)> $customCreators =
        dict[];

    protected dict<string, TDriver> $drivers = dict[];

    public function __construct(protected Container $container) {
        $this->config = $container->bound<ConfigRepository>()
            ? $container->make<ConfigRepository>()
            : new \Illuminate\Config\Repository();
    }

    abstract public function getDefaultDriver(): ?string;

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function driver(?string $driver = null): TDriver {
        $driver = $driver is null || $driver === ''
            ? $this->getDefaultDriver()
            : $driver;
        if ($driver is null)
            throw new \InvalidArgumentException(
                'Unable to resolve NULL driver for ['.nameof static.'].',
            );
        $created = $this->drivers[$driver] ?? null;
        if ($created is nonnull) return $created;
        $created = $this->createDriver($driver);
        $this->drivers[$driver] = $created;
        return $created;
    }

    protected function createDriver(string $driver): TDriver {
        if (\HH\Lib\C\contains_key($this->customCreators, $driver))
            return $this->callCustomCreator($driver);
        return $this->createNamedDriver($driver);
    }

    // Laravel's create{Driver}Driver() lookup: build the named driver, or
    // throw for a driver the manager does not support.
    protected function createNamedDriver(string $driver): TDriver {
        throw new \InvalidArgumentException(
            'Driver ['.$driver.'] not supported.',
        );
    }

    protected function callCustomCreator(string $driver): TDriver {
        return $this->customCreators[$driver]($this->container);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function extend(
        string $driver,
        (function(Container): TDriver) $callback,
    ): this {
        $this->customCreators[$driver] = $callback;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getDrivers(): dict<string, TDriver> {
        return $this->drivers;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getContainer(): Container {
        return $this->container;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setContainer(Container $container): this {
        $this->container = $container;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function forgetDrivers(): this {
        $this->drivers = dict[];
        return $this;
    }
}
