namespace Illuminate\Cache;

use type Illuminate\Config\Repository as Config;
use type Illuminate\Contracts\Cache\Factory;
use type Illuminate\Contracts\Cache\Repository as RepositoryContract;
use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Support\ServiceProvider;

/**
 * Laravel's Illuminate\Cache\CacheServiceProvider. Laravel's "cache"
 * binding is the CacheManager class (and the cache Factory contract),
 * "cache.store" is the Repository class (and its contract), and
 * RateLimiter uses the cache.limiter store. The manager's config is the
 * "cache" item of the bound config Repository, read into a CacheConfig
 * shape (keys a shape does not declare are dropped). Laravel's cache.psr6 adapter and memcached.connector are not
 * ported: there is no PSR-6 package or Memcached driver.
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class CacheServiceProvider extends ServiceProvider implements DeferrableProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->app->withServices($services ==> {
            $services->singleton<CacheManager>(
                $container ==> new CacheManager(
                    $container,
                    self::config($container),
                    null,
                    $container->bound<\Hacklar\Clock>()
                        ? $container->get<\Hacklar\Clock>()
                        : null,
                ),
            );
            $services->bind<Factory>(
                $container ==> $container->get<CacheManager>(),
            );
            $services->singleton<Repository>(
                $container ==> $container->get<CacheManager>()->driver(),
            );
            $services->bind<RepositoryContract>(
                $container ==> $container->get<Repository>(),
            );
            $services->singleton<RateLimiter>($container ==> {
                $limiter = $container->bound<Config>()
                    ? $container->get<Config>()->get('cache.limiter')
                    : null;
                return new RateLimiter(
                    $container->get<CacheManager>()
                        ->driver($limiter is string ? $limiter : null),
                    $container->bound<\Hacklar\Clock>()
                        ? $container->get<\Hacklar\Clock>()
                        : null,
                );
            });
        });
    }

    // Get the services provided by the provider.
    <<__Override>>
    public function provides(): vec<class<nonnull>> {
        return vec[
            CacheManager::class,
            Factory::class,
            Repository::class,
            RepositoryContract::class,
            RateLimiter::class,
        ];
    }

    // The cache config, checked key by key: Hack's `as` cannot check a
    // shape with generic fields, and config is untyped.
    private static function config(
        \Illuminate\Container\Container $container,
    ): CacheConfig {
        $result = shape();
        if (!$container->bound<Config>()) return $result;
        $config = $container->get<Config>()->get('cache');
        if (!($config is KeyedContainer<_, _>)) return $result;
        $default = $config['default'] ?? null;
        if ($default is string) $result['default'] = $default;
        $prefix = $config['prefix'] ?? null;
        if ($prefix is string) $result['prefix'] = $prefix;
        $stores = $config['stores'] ?? null;
        if ($stores is KeyedContainer<_, _>) {
            $result['stores'] = dict[];
            foreach ($stores as $name => $store) {
                if ($store is KeyedContainer<_, _>)
                    $result['stores'][(string)$name] = self::store($store);
            }
        }
        return $result;
    }

    private static function store(
        KeyedContainer<arraykey, mixed> $store,
    ): CacheStoreConfig {
        $result = shape();
        foreach ($store as $key => $value) {
            switch ($key) {
                case 'driver':
                    $result['driver'] = $value as string;
                    break;
                case 'store':
                    $result['store'] = $value as string;
                    break;
                case 'name':
                    $result['name'] = $value as string;
                    break;
                case 'events':
                    $result['events'] = $value as bool;
                    break;
                case 'prefix':
                    $result['prefix'] = $value as string;
                    break;
                case 'serialize':
                    $result['serialize'] = $value as bool;
                    break;
                case 'path':
                    $result['path'] = $value as string;
                    break;
                case 'lock_path':
                    $result['lock_path'] = $value as ?string;
                    break;
                case 'permission':
                    $result['permission'] = $value as ?int;
                    break;
                case 'connection':
                    $result['connection'] = $value as ?string;
                    break;
                case 'lock_connection':
                    $result['lock_connection'] = $value as ?string;
                    break;
                case 'table':
                    $result['table'] = $value as string;
                    break;
                case 'lock_table':
                    $result['lock_table'] = $value as string;
                    break;
                case 'lock_lottery':
                    if ($value is null) {
                        $result['lock_lottery'] = null;
                    } else {
                        $lottery = $value as KeyedContainer<_, _>;
                        $result['lock_lottery'] =
                            tuple($lottery[0] as int, $lottery[1] as int);
                    }
                    break;
                case 'lock_timeout':
                    $result['lock_timeout'] = $value as int;
                    break;
                case 'stores':
                    $names = vec[];
                    foreach (($value as Traversable<_>) as $name) {
                        $names[] = $name as string;
                    }
                    $result['stores'] = $names;
                    break;
                case 'key':
                    $result['key'] = $value as string;
                    break;
                case 'disk':
                    $result['disk'] = $value as ?string;
                    break;
                default:
                    break;
            }
        }
        return $result;
    }
}
