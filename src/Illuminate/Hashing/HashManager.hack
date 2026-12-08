namespace Illuminate\Hashing;

use namespace HH\Lib\C;
use type Illuminate\Config\Repository;
use type Illuminate\Contracts\Container\Container;
use type Illuminate\Contracts\Hashing\Hasher;

// A custom hashing driver creator, given the container.
type HashDriverCreator = (function(Container): Hasher);

/**
 * Laravel's Illuminate\Hashing\HashManager. There is no Support\Manager
 * here, so the manager keeps its own driver cache and custom creators
 * (driver, extend, getDrivers, forgetDrivers, getContainer, setContainer).
 * The hashing.* config comes from the config Repository bound in the
 * container, when there is one. Laravel's create{Name}Driver lookup by
 * method name is an explicit switch, and verifyConfiguration's
 * method_exists check is a type test on the shipped drivers.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's manager is extensible. */
class HashManager implements Hasher {
    // The registered custom driver creators.
    protected dict<string, HashDriverCreator> $customCreators = dict[];

    // The created drivers.
    protected dict<string, Hasher> $drivers = dict[];

    // Create a new manager instance.
    public function __construct(protected Container $container) {}

    // Create an instance of the Bcrypt hash Driver.
    public function createBcryptDriver(): BcryptHasher {
        return new BcryptHasher($this->options('hashing.bcrypt'));
    }

    // Create an instance of the Argon2i hash Driver.
    public function createArgonDriver(): ArgonHasher {
        return new ArgonHasher($this->options('hashing.argon'));
    }

    // Create an instance of the Argon2id hash Driver.
    public function createArgon2idDriver(): Argon2IdHasher {
        return new Argon2IdHasher($this->options('hashing.argon'));
    }

    // Get information about the given hashed value.
    public function info(string $hashedValue): dict<arraykey, mixed> {
        return $this->driver()->info($hashedValue);
    }

    // Hash the given value.
    public function make(
        string $value,
        dict<string, mixed> $options = dict[],
    ): string {
        return $this->driver()->make($value, $options);
    }

    // Check the given plain value against a hash.
    public function check(
        string $value,
        ?string $hashedValue,
        dict<string, mixed> $options = dict[],
    ): bool {
        return $this->driver()->check($value, $hashedValue, $options);
    }

    // Check if the given hash has been hashed using the given options.
    public function needsRehash(
        string $hashedValue,
        dict<string, mixed> $options = dict[],
    ): bool {
        return $this->driver()->needsRehash($hashedValue, $options);
    }

    // Determine if a given string is already hashed. HHVM reports an
    // unknown algorithm as 0 where PHP reports null.
    public function isHashed(string $value): bool {
        $algo = $this->driver()->info($value)['algo'] ?? null;
        return $algo is nonnull && $algo !== 0 && $algo !== '';
    }

    // Get the default driver name.
    public function getDefaultDriver(): string {
        $driver = $this->config('hashing.driver');
        return $driver is string ? $driver : 'bcrypt';
    }

    // Verifies that the configuration is less than or equal to what is
    // configured.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function verifyConfiguration(string $value): bool {
        $driver = $this->driver();
        if ($driver is BcryptHasher)
            return $driver->verifyConfiguration($value);
        if ($driver is ArgonHasher) return $driver->verifyConfiguration($value);
        return true;
    }

    // Get a driver instance.
    public function driver(?string $driver = null): Hasher {
        $driver ??= $this->getDefaultDriver();
        $instance = $this->drivers[$driver] ?? null;
        if ($instance is null) {
            $instance = $this->createDriver($driver);
            $this->drivers[$driver] = $instance;
        }
        return $instance;
    }

    // Call a custom driver creator.
    protected function callCustomCreator(string $driver): Hasher {
        return $this->customCreators[$driver]($this->container);
    }

    // Create a new driver instance.
    protected function createDriver(string $driver): Hasher {
        if (C\contains_key($this->customCreators, $driver))
            return $this->callCustomCreator($driver);
        switch ($driver) {
            case 'bcrypt':
                return $this->createBcryptDriver();
            case 'argon':
                return $this->createArgonDriver();
            case 'argon2id':
                return $this->createArgon2idDriver();
            default:
                throw new \InvalidArgumentException(
                    'Driver ['.$driver.'] not supported.',
                );
        }
    }

    // Register a custom driver creator.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function extend(string $driver, HashDriverCreator $callback): this {
        $this->customCreators[$driver] = $callback;
        return $this;
    }

    // Get all of the created drivers.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getDrivers(): dict<string, Hasher> {
        return $this->drivers;
    }

    // Get the container instance used by the manager.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getContainer(): Container {
        return $this->container;
    }

    // Set the container instance used by the manager.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setContainer(Container $container): this {
        $this->container = $container;
        return $this;
    }

    // Forget all of the resolved driver instances.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function forgetDrivers(): this {
        $this->drivers = dict[];
        return $this;
    }

    private function config(string $key): mixed {
        return $this->container->bound<Repository>()
            ? $this->container->get<Repository>()->get($key)
            : null;
    }

    private function options(string $key): dict<string, mixed> {
        $options = $this->config($key);
        if (!($options is KeyedContainer<_, _>)) return dict[];
        $result = dict[];
        foreach ($options as $name => $value) {
            $result[(string)$name] = $value;
        }
        return $result;
    }
}
