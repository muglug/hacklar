namespace Illuminate\Cache;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Contracts\Container\Container;
use type Illuminate\Contracts\Cache\Store;
use type Illuminate\Events\Dispatcher;

// Laravel's cache config: the default store, the shared key prefix and
// each store's entry.
type CacheConfig = shape(
    ?'default' => string,
    ?'prefix' => string,
    ?'stores' => dict<string, CacheStoreConfig>,
);

type CacheDriverCreator = (function(Container, CacheStoreConfig): Repository);

// Laravel's forgetDriver() takes one store name or a list of them.
case type CacheStoreNames = string | vec<string>;

/**
 * Laravel's cache manager. The config is a typed shape rather than the
 * config repository, and the event dispatcher is passed in, since a
 * generic Dispatcher cannot be resolved from the container by type.
 * Database, Redis and filesystem services come from the container. The
 * apc driver uses HHVM's built-in APC; the storage driver uses the bound
 * FilesystemManager's disk; the memcached driver uses HHVM's memcached
 * extension through the bound MemcachedConnector. The dynamodb driver is
 * not ported (no AWS SDK); the session driver uses the Illuminate\Session\Store bound in the
 * container.
 * Laravel's extend() binds the creator closure to the manager; Hack
 * closures cannot be rebound, so creators receive the container and the
 * store config.
 */
final class CacheManager implements \Illuminate\Contracts\Cache\Factory {
    private dict<string, Repository> $stores = dict[];
    private dict<string, Repository> $memoized = dict[];
    private dict<string, CacheDriverCreator> $customCreators = dict[];

    public function __construct(
        private Container $app,
        private CacheConfig $config = shape(),
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        private ?Dispatcher<RepositoryEvent> $events = null,
        // Stands in for Carbon's test clock in the stores' expiry checks.
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        private ?\Hacklar\Clock $clock = null,
    ) {}

    public function store(?string $name = null): Repository {
        $name ??= $this->getDefaultDriver();
        $store = $this->stores[$name] ?? null;
        if ($store is nonnull) return $store;
        $store = $this->resolve($name);
        $this->stores[$name] = $store;
        return $store;
    }

    public function driver(?string $driver = null): Repository {
        return $this->store($driver);
    }

    // A repository that remembers each read of the store for its lifetime.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function memo(?string $driver = null): Repository {
        $driver ??= $this->getDefaultDriver();
        $memoized = $this->memoized[$driver] ?? null;
        if ($memoized is nonnull) return $memoized;
        $repository = $this->repository(
            new MemoizedStore($driver, $this->store($driver)),
            shape('events' => false),
        );
        $this->memoized[$driver] = $repository;
        return $repository;
    }

    public function resolve(string $name): Repository {
        $config = $this->getConfig($name);
        if ($config is null) {
            throw new \InvalidArgumentException(
                'Cache store ['.$name.'] is not defined.',
            );
        }
        if (!Shapes::keyExists($config, 'store')) $config['store'] = $name;
        return $this->build($config);
    }

    public function build(CacheStoreConfig $config): Repository {
        if (!Shapes::keyExists($config, 'store'))
            $config['store'] = $config['name'] ?? 'ondemand';
        $driver = $config['driver'] ?? '';
        if (C\contains_key($this->customCreators, $driver))
            return $this->callCustomCreator($config);
        switch ($driver) {
            case 'apc':
                return $this->createApcDriver($config);
            case 'array':
                return $this->createArrayDriver($config);
            case 'database':
                return $this->createDatabaseDriver($config);
            case 'failover':
                return $this->createFailoverDriver($config);
            case 'file':
                return $this->createFileDriver($config);
            case 'memcached':
                return $this->createMemcachedDriver($config);
            case 'null':
                return $this->createNullDriver();
            case 'redis':
                return $this->createRedisDriver($config);
            case 'session':
                return $this->createSessionDriver($config);
            case 'storage':
                return $this->createStorageDriver($config);
            default:
                throw new \InvalidArgumentException(
                    'Driver ['.$driver.'] is not supported.',
                );
        }
    }

    protected function callCustomCreator(CacheStoreConfig $config): Repository {
        $creator = $this->customCreators[$config['driver'] ?? ''];
        return $creator($this->app, $config);
    }

    protected function createApcDriver(CacheStoreConfig $config): Repository {
        return $this->repository(
            new ApcStore(new ApcWrapper(), $this->getPrefix($config)),
            $config,
        );
    }

    protected function createMemcachedDriver(
        CacheStoreConfig $config,
    ): Repository {
        $connector = $this->app->bound<MemcachedConnector>()
            ? $this->app->get<MemcachedConnector>()
            : new MemcachedConnector();
        $memcached = $connector->connect(
            $config['servers'] ?? vec[],
            $config['persistent_id'] ?? null,
            $config['options'] ?? dict[],
            Vec\filter($config['sasl'] ?? vec[], $item ==> $item !== ''),
        );
        return $this->repository(
            new MemcachedStore(
                $memcached,
                $this->getPrefix($config),
                $this->clock,
            ),
            $config,
        );
    }

    protected function createArrayDriver(CacheStoreConfig $config): Repository {
        return $this->repository(
            new ArrayStore($config['serialize'] ?? false, $this->clock),
            $config,
        );
    }

    protected function createDatabaseDriver(
        CacheStoreConfig $config,
    ): Repository {
        $connection = $this->connection($config['connection'] ?? null);
        $store = new DatabaseStore(
            $connection,
            $config['table'] ?? 'cache',
            $this->getPrefix($config),
            $config['lock_table'] ?? 'cache_locks',
            Shapes::keyExists($config, 'lock_lottery')
                ? $config['lock_lottery']
                : tuple(2, 100),
            $config['lock_timeout'] ?? 86400,
            $this->clock,
        );
        return $this->repository(
            $store->setLockConnection(
                $this->connection(
                    $config['lock_connection'] ?? $config['connection'] ?? null,
                ),
            ),
            $config,
        );
    }

    private function connection(?string $name): \Hacklar\Executor {
        return $name is null
            ? $this->app->get<\Illuminate\Database\Connection>()
            : $this->app
                ->get<\Illuminate\Database\DatabaseManager>()
                ->connection($name);
    }

    protected function createFailoverDriver(
        CacheStoreConfig $config,
    ): Repository {
        $config['events'] = false;
        return $this->repository(
            new FailoverStore($this, $this->events, $config['stores'] ?? vec[]),
            $config,
        );
    }

    protected function createFileDriver(CacheStoreConfig $config): Repository {
        $path = $config['path'] ?? null;
        if ($path is null || $path === '')
            throw new \InvalidArgumentException(
                'File caches require a cache path.',
            );
        $files = $this->app->bound<\Illuminate\Filesystem\Filesystem>()
            ? $this->app->get<\Illuminate\Filesystem\Filesystem>()
            : new \Illuminate\Filesystem\Filesystem();
        return $this->repository(
            (
                new FileStore(
                    $files,
                    $path,
                    $config['permission'] ?? null,
                    $this->clock,
                )
            )->setLockDirectory($config['lock_path'] ?? null),
            $config,
        );
    }

    // Create an instance of the storage cache driver.
    protected function createStorageDriver(
        CacheStoreConfig $config,
    ): Repository {
        return $this->repository(
            new StorageStore(
                $this->app
                    ->get<\Illuminate\Filesystem\FilesystemManager>()
                    ->disk($config['disk'] ?? null),
                $config['path'] ?? '',
                $this->getPrefix($config),
                $this->clock,
            ),
            $config,
        );
    }

    protected function createNullDriver(): Repository {
        return $this->repository(new NullStore());
    }

    protected function createRedisDriver(CacheStoreConfig $config): Repository {
        $connection = $config['connection'] ?? 'default';
        $store = new RedisStore(
            $this->app->get<\Illuminate\Redis\RedisManager>(),
            $this->getPrefix($config),
            $connection,
        );
        return $this->repository(
            $store->setLockConnection(
                $config['lock_connection'] ?? $connection,
            ),
            $config,
        );
    }

    protected function createSessionDriver(
        CacheStoreConfig $config,
    ): Repository {
        if (!$this->app->bound<\Illuminate\Session\Store>()) {
            throw new \InvalidArgumentException(
                'Session store requires session manager to be available in container.',
            );
        }
        return $this->repository(
            new SessionStore(
                $this->app->get<\Illuminate\Session\Store>(),
                $config['key'] ?? '_cache',
                $this->clock,
            ),
            $config,
        );
    }

    // A repository over the store, dispatching the manager's events unless
    // the config turns them off.
    public function repository(
        Store $store,
        CacheStoreConfig $config = shape(),
    ): Repository {
        $named = shape();
        $name = $config['store'] ?? null;
        if ($name is nonnull) $named['store'] = $name;
        $repository = new Repository($store, $named, $this->clock);
        if ($config['events'] ?? true) $this->setEventDispatcher($repository);
        return $repository;
    }

    protected function setEventDispatcher(Repository $repository): void {
        $events = $this->events;
        if ($events is null) return;
        $repository->setEventDispatcher($events);
    }

    // Gives every resolved store the manager's current dispatcher.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function refreshEventDispatcher(
        ?Dispatcher<RepositoryEvent> $events = null,
    ): void {
        if ($events is nonnull) $this->events = $events;
        foreach ($this->stores as $repository) {
            $this->setEventDispatcher($repository);
        }
    }

    protected function getPrefix(CacheStoreConfig $config): string {
        return $config['prefix'] ?? $this->config['prefix'] ?? '';
    }

    protected function getConfig(string $name): ?CacheStoreConfig {
        return $name !== 'null'
            ? ($this->config['stores'] ?? dict[])[$name] ?? null
            : shape('driver' => 'null');
    }

    public function getDefaultDriver(): string {
        return $this->config['default'] ?? 'null';
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setDefaultDriver(string $name): void {
        $this->config['default'] = $name;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function forgetDriver(?CacheStoreNames $name = null): this {
        $name ??= $this->getDefaultDriver();
        foreach ($name is string ? vec[$name] : $name as $store) {
            unset($this->stores[$store]);
        }
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function purge(?string $name = null): void {
        $name ??= $this->getDefaultDriver();
        unset($this->stores[$name]);
        unset($this->memoized[$name]);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function extend(string $driver, CacheDriverCreator $callback): this {
        $this->customCreators[$driver] = $callback;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setApplication(Container $app): this {
        $this->app = $app;
        return $this;
    }
}
