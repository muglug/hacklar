namespace Illuminate\Session;

use namespace HH\Lib\Str;
use type Hacklar\{SessionConfig, SessionSerialization};
use type Illuminate\Config\Repository as Config;
use type Illuminate\Container\Container;
use type Illuminate\Session\Middleware\StartSession;
use type Illuminate\Support\ServiceProvider;

/**
 * Laravel's Illuminate\Session\SessionServiceProvider. Laravel's "session"
 * binding is the SessionManager class and StartSession resolves cache
 * stores for session blocking from the bound CacheManager. The manager's
 * config is the "session" item of the bound config Repository, read into
 * a SessionConfig shape. Laravel's "session.store" binding (the default
 * driver's Store) is not bound: requests are served concurrently, so each
 * request builds its own Store (see SessionManager).
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class SessionServiceProvider extends ServiceProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->registerSessionManager();
        $this->app->withServices($services ==> {
            $services->singleton<StartSession>(
                $container ==> new StartSession(
                    $container->get<SessionManager>(),
                    $driver ==> $container
                        ->get<\Illuminate\Cache\CacheManager>()
                        ->store($driver),
                ),
            );
        });
    }

    // Register the session manager instance.
    protected function registerSessionManager(): void {
        $this->app->withServices($services ==> {
            $services->singleton<SessionManager>($container ==> {
                $driver = self::item($container, 'driver');
                return new SessionManager(
                    $container,
                    $driver is string ? $driver : null,
                    $container->bound<\Hacklar\Clock>()
                        ? $container->get<\Hacklar\Clock>()
                        : null,
                    self::config($container),
                );
            });
        });
    }

    // The session config, checked key by key: config is untyped.
    private static function config(Container $container): SessionConfig {
        $config = shape();
        $lifetime = self::item($container, 'lifetime');
        if ($lifetime is int) $config['lifetime'] = $lifetime;
        $files = self::item($container, 'files');
        if ($files is string) $config['files'] = $files;
        $cookie = self::item($container, 'cookie');
        if ($cookie is string) $config['cookie'] = $cookie;
        $serialization = self::item($container, 'serialization');
        if ($serialization is string)
            $config['serialization'] =
                SessionSerialization::assert($serialization);
        $encrypt = self::item($container, 'encrypt');
        if ($encrypt is bool) $config['encrypt'] = $encrypt;
        $connection = self::item($container, 'connection');
        if ($connection is string) {
            $config['redis_connection'] = $connection;
            $config['database_connection'] = $connection;
        }
        $table = self::item($container, 'table');
        if ($table is string) $config['database_table'] = $table;
        $store = self::item($container, 'store');
        if ($store is string) $config['store'] = $store;
        $expireOnClose = self::item($container, 'expire_on_close');
        if ($expireOnClose is bool) $config['expire_on_close'] = $expireOnClose;
        $lottery = self::item($container, 'lottery');
        if ($lottery is KeyedContainer<_, _>) {
            $chances = $lottery[0] ?? null;
            $outOf = $lottery[1] ?? null;
            if ($chances is int && $outOf is int)
                $config['lottery'] = tuple($chances, $outOf);
        }
        $options = shape();
        $path = self::item($container, 'path');
        if ($path is string) $options['path'] = $path;
        $domain = self::item($container, 'domain');
        if ($domain is string) $options['domain'] = $domain;
        $secure = self::item($container, 'secure');
        if ($secure is bool) $options['secure'] = $secure;
        $httpOnly = self::item($container, 'http_only');
        if ($httpOnly is bool) $options['http_only'] = $httpOnly;
        if (self::has($container, 'same_site')) {
            $sameSite = self::item($container, 'same_site');
            $options['same_site'] = $sameSite is string && $sameSite !== ''
                ? Str\capitalize(Str\lowercase($sameSite))
                : null;
        }
        $partitioned = self::item($container, 'partitioned');
        if ($partitioned is bool) $options['partitioned'] = $partitioned;
        if ($options !== shape()) $config['cookie_options'] = $options;
        return $config;
    }

    private static function has(Container $container, string $key): bool {
        return $container->bound<Config>() &&
            $container->get<Config>()->has('session.'.$key);
    }

    private static function item(Container $container, string $key): mixed {
        if (!$container->bound<Config>()) return null;
        return $container->get<Config>()->get('session.'.$key);
    }
}
