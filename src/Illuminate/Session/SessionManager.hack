namespace Illuminate\Session;

use namespace HH\Lib\C;
use type Illuminate\Contracts\Container\Container;
use type HackCompat\Session\SessionHandlerInterface;
use type Illuminate\Contracts\Encryption\Encrypter;
use type Illuminate\Database\{Connection, DatabaseManager};
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Cache\{CacheManager, RedisStore, Repository};
use type Illuminate\Redis\RedisManager;
use type Hacklar\{Clock, Executor, SessionConfig, SessionSerialization};

/**
 * Laravel's driver() returns a Store wrapping the handler. The process
 * here serves concurrent requests, so driver() returns the shared handler
 * and each request gets its own Store from buildSession. The config is a
 * typed shape rather than the config repository, and the default driver
 * is held on the manager.
 */
final class SessionManager {
    private dict<string, (function(Container): SessionHandlerInterface)>
        $creators = dict[];
    private dict<string, SessionHandlerInterface> $drivers = dict[];
    private keyset<string> $resolving = keyset[];

    public function __construct(
        private Container $container,
        private ?string $defaultDriver = null,
        private ?Clock $clock = null,
        private SessionConfig $config = shape(),
    ) {}

    public function getDefaultDriver(): ?string {
        return $this->defaultDriver;
    }

    // Laravel takes a backed enum too; a Hack enum declared `as string`
    // passes as its string value.
    public function setDefaultDriver(?string $name): void {
        $this->defaultDriver = $name;
    }

    public function driver(?string $driver = null): SessionHandlerInterface {
        $name = $driver is null || $driver === '' || $driver === '0'
            ? $this->getDefaultDriver()
            : $driver;
        if ($name is null) {
            throw new \InvalidArgumentException(
                'Unable to resolve NULL driver for ['.nameof self.'].',
            );
        }
        $cached = $this->drivers[$name] ?? null;
        if ($cached is nonnull) return $cached;
        if (C\contains($this->resolving, $name)) {
            throw new \LogicException('Circular session driver ['.$name.'].');
        }
        $this->resolving[] = $name;
        try {
            $handler = $this->createDriver($name);
            $this->drivers[$name] = $handler;
            return $handler;
        } finally {
            unset($this->resolving[$name]);
        }
    }

    protected function createDriver(string $driver): SessionHandlerInterface {
        $creator = $this->creators[$driver] ?? null;
        if ($creator is nonnull) return $creator($this->container);

        switch ($driver) {
            case 'array':
                return $this->createArrayDriver();
            case 'file':
                return $this->createFileDriver();
            case 'cookie':
                return $this->createCookieDriver();
            case 'database':
                return $this->createDatabaseDriver();
            case 'redis':
                return $this->createRedisDriver();
            case 'null':
                return $this->createNullDriver();
            default:
                throw new \InvalidArgumentException(
                    'Driver ['.$driver.'] not supported.',
                );
        }
    }

    protected function createArrayDriver(): ArraySessionHandler {
        return new ArraySessionHandler($this->lifetime(), $this->clock);
    }

    protected function createFileDriver(): FileSessionHandler {
        $path = $this->config['files'] ?? null;
        if ($path is null || $path === '')
            throw new \InvalidArgumentException(
                'File sessions require the files session path.',
            );
        return new FileSessionHandler(
            $this->container->bound<Filesystem>()
                ? $this->container->get<Filesystem>()
                : new Filesystem(),
            $path,
            $this->lifetime(),
            $this->clock,
        );
    }

    protected function createCookieDriver(): CookieSessionHandler {
        return new CookieSessionHandler(
            $this->container->get<Encrypter>(),
            $this->lifetime(),
            $this->config['expire_on_close'] ?? false,
            $this->clock,
        );
    }

    protected function createDatabaseDriver(): DatabaseSessionHandler {
        return new DatabaseSessionHandler(
            $this->getDatabaseConnection(),
            $this->config['database_table'] ?? DatabaseSessionHandler::TABLE,
            $this->lifetime(),
            $this->config['database_metadata'] ?? false,
            $this->config['database_user_id'] ?? null,
            $this->clock,
        );
    }

    // Get the database connection for the database driver.
    protected function getDatabaseConnection(): Executor {
        $connection = $this->config['database_connection'] ?? null;
        return $connection is null
            ? $this->container->get<Connection>()
            : $this->container->get<DatabaseManager>()->connection($connection);
    }

    // Laravel's redis driver: a cache handler over the cache's redis store,
    // switched to the session's Redis connection.
    protected function createRedisDriver(): CacheBasedSessionHandler {
        $handler = $this->createCacheHandler('redis');
        $store = $handler->getCache()->getStore();
        if ($store is RedisStore)
            $store->setConnection(
                $this->config['redis_connection'] ?? 'default',
            );
        return $handler;
    }

    // A handler over a copy of the named cache store. Without a cache
    // manager in the container, the redis store is built from the
    // container's Redis connections.
    protected function createCacheHandler(
        string $driver,
    ): CacheBasedSessionHandler {
        $store = $this->config['store'] ?? null;
        $store = $store is null || $store === '' ? $driver : $store;
        $cache = $this->container->bound<CacheManager>()
            ? clone $this->container->get<CacheManager>()->store($store)
            : new Repository(
                new RedisStore($this->container->get<RedisManager>()),
            );
        return new CacheBasedSessionHandler($cache, $this->lifetime());
    }

    // Build the session instance for a request, encrypted when the config
    // asks for it. The cookie handler encrypts its own payload.
    public function buildSession(SessionHandlerInterface $handler): Store {
        return ($this->config['encrypt'] ?? false) &&
            !($handler is CookieSessionHandler)
            ? $this->buildEncryptedSession($handler)
            : new Store(
                $this->config['cookie'] ?? Store::COOKIE,
                $handler,
                null,
                $this->config['serialization'] ?? SessionSerialization::PHP,
            );
    }

    // Build the encrypted session instance.
    protected function buildEncryptedSession(
        SessionHandlerInterface $handler,
    ): EncryptedStore {
        return new EncryptedStore(
            $this->config['cookie'] ?? Store::COOKIE,
            $handler,
            $this->container->get<Encrypter>(),
            null,
            $this->config['serialization'] ?? SessionSerialization::PHP,
        );
    }

    // The session lifetime in minutes, as Laravel's session.lifetime.
    private function lifetime(): int {
        return $this->config['lifetime'] ?? 120;
    }

    protected function createNullDriver(): NullSessionHandler {
        return new NullSessionHandler();
    }

    public function extend(
        string $driver,
        (function(Container): SessionHandlerInterface) $callback,
    ): this {
        $this->creators[$driver] = $callback;
        return $this;
    }

    public function getDrivers(): dict<string, SessionHandlerInterface> {
        return $this->drivers;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Preserve Laravel's fluent manager API. */
    public function forgetDrivers(): this {
        $this->drivers = dict[];
        return $this;
    }

    public function getContainer(): Container {
        return $this->container;
    }

    public function getSessionConfig(): SessionConfig {
        return $this->config;
    }

    public function shouldBlock(): bool {
        return $this->config['block'] ?? false;
    }

    public function blockDriver(): ?string {
        return $this->config['block_store'] ?? null;
    }

    public function defaultRouteBlockLockSeconds(): int {
        return $this->config['block_lock_seconds'] ?? 10;
    }

    public function defaultRouteBlockWaitSeconds(): int {
        return $this->config['block_wait_seconds'] ?? 10;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Preserve Laravel's fluent manager API. */
    public function setContainer(Container $container): this {
        $this->container = $container;
        return $this;
    }
}
