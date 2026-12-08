namespace Illuminate\Redis;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Config\Repository as Config;
use type Illuminate\Contracts\Redis\Factory;
use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Redis\Connections\Connection;
use type Illuminate\Support\ServiceProvider;

/**
 * Laravel's Illuminate\Redis\RedisServiceProvider. Laravel's "redis"
 * binding is the RedisManager class (and the Redis Factory contract), and
 * "redis.connection" is the default Connection. Connections come from the
 * database.redis config of the bound config Repository: each named entry
 * (other than client, options and clusters) with a url, or host, port,
 * username, password and database, and each entry of clusters as a list
 * of seed URLs. The key prefix is options.prefix, as in Laravel. The
 * client option is ignored: there is one native client.
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class RedisServiceProvider extends ServiceProvider implements DeferrableProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->app->withServices($services ==> {
            $services->singleton<RedisManager>($container ==> {
                $config = $container->bound<Config>()
                    ? $container->get<Config>()->get('database.redis')
                    : null;
                return self::manager(
                    $config is KeyedContainer<_, _> ? $config : dict[],
                );
            });
            $services->bind<Factory>(
                $container ==> $container->get<RedisManager>(),
            );
            $services->bind<Connection>(
                $container ==> $container->get<RedisManager>()->connection(),
            );
        });
    }

    // Get the services provided by the provider.
    <<__Override>>
    public function provides(): vec<class<nonnull>> {
        return vec[RedisManager::class, Factory::class, Connection::class];
    }

    private static function manager(
        KeyedContainer<arraykey, mixed> $config,
    ): RedisManager {
        $options = $config['options'] ?? null;
        $prefix = $options is KeyedContainer<_, _>
            ? (string)($options['prefix'] ?? '')
            : '';
        $connections = dict[];
        foreach ($config as $name => $entry) {
            if (C\contains(keyset['client', 'options', 'clusters'], $name))
                continue;
            if ($entry is KeyedContainer<_, _>)
                $connections[(string)$name] = self::connect($entry, $prefix);
        }
        $clusters = $config['clusters'] ?? null;
        if ($clusters is KeyedContainer<_, _>) {
            foreach ($clusters as $name => $seeds) {
                if (!($seeds is Traversable<_>)) continue;
                $urls = vec[];
                foreach ($seeds as $seed) {
                    if ($seed is KeyedContainer<_, _>)
                        $urls[] = (string)($seed['url'] ?? '');
                    else if ($seed is string)
                        $urls[] = $seed;
                }
                $connections[(string)$name] = Connection::cluster(
                    Vec\filter($urls, $url ==> $url !== ''),
                    $prefix,
                );
            }
        }
        $default = $connections['default'] ??
            new Connection('127.0.0.1', 6379, '', '', 0, $prefix);
        $manager = new RedisManager($default);
        foreach ($connections as $name => $connection) {
            if ($name !== 'default') $manager->add($name, $connection);
        }
        return $manager;
    }

    private static function connect(
        KeyedContainer<arraykey, mixed> $config,
        string $prefix,
    ): Connection {
        $database = (int)($config['database'] ?? 0);
        $url = (string)($config['url'] ?? '');
        if ($url !== '') return Connection::fromUrl($url, $database, $prefix);
        return new Connection(
            (string)($config['host'] ?? '127.0.0.1'),
            (int)($config['port'] ?? 6379),
            (string)($config['password'] ?? ''),
            (string)($config['username'] ?? ''),
            $database,
            $prefix,
        );
    }
}
