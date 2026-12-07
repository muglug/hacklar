namespace Illuminate\Session;

use namespace HH\Lib\C;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Encryption\Encrypter;
use type Illuminate\Database\{Connection, DatabaseManager};
use type Illuminate\Redis\RedisManager;
use type Hacklar\{Clock, SessionConfig, SessionStore};

final class SessionManager {
    private dict<string, (function(Container): SessionStore)> $creators =
        dict[];
    private dict<string, SessionStore> $drivers = dict[];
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

    public function setDefaultDriver(?string $name): void {
        $this->defaultDriver = $name;
    }

    public function driver(?string $driver = null): SessionStore {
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

    protected function createDriver(string $driver): SessionStore {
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
        return new ArraySessionHandler($this->clock);
    }

    protected function createFileDriver(): FileSessionHandler {
        if (!$this->container->bound<FileSessionHandler>())
            throw new \InvalidArgumentException(
                'File sessions require a FileSessionHandler binding.',
            );
        return $this->container->get<FileSessionHandler>();
    }

    protected function createCookieDriver(): CookieSessionHandler {
        return new CookieSessionHandler(
            $this->container->get<Encrypter>(),
            $this->clock,
        );
    }

    protected function createDatabaseDriver(): DatabaseSessionHandler {
        $connection = $this->config['database_connection'] ?? null;
        $database = $connection is null
            ? $this->container->get<Connection>()
            : $this->container->get<DatabaseManager>()->connection($connection);
        return new DatabaseSessionHandler(
            $database,
            $this->config['database_table'] ?? DatabaseSessionHandler::TABLE,
            $this->config['database_metadata'] ?? false,
            $this->config['database_user_id'] ?? null,
            $this->clock,
        );
    }

    protected function createRedisDriver(): CacheBasedSessionHandler {
        $redis = $this->container->get<RedisManager>();
        return new CacheBasedSessionHandler(
            $redis->connection($this->config['redis_connection'] ?? 'default'),
        );
    }

    protected function createNullDriver(): NullSessionHandler {
        return new NullSessionHandler();
    }

    public function extend(
        string $driver,
        (function(Container): SessionStore) $callback,
    ): this {
        $this->creators[$driver] = $callback;
        return $this;
    }

    public function getDrivers(): dict<string, SessionStore> {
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
