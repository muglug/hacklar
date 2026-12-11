namespace Illuminate\Broadcasting;

use type Illuminate\Config\Repository as Config;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Broadcasting\{
    Broadcaster as BroadcasterContract,
    Factory as BroadcastingFactory,
};
use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Support\ServiceProvider;

/**
 * Laravel's Illuminate\Broadcasting\BroadcastServiceProvider: binds the
 * BroadcastManager (and the broadcasting Factory contract) and the default
 * connection's Broadcaster. The manager's config is the "broadcasting"
 * item of the bound config Repository, read into a BroadcastingConfig
 * shape key by key; keys the shape does not declare are dropped, and a
 * connection's HTTP client cannot come from config.
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class BroadcastServiceProvider
    extends ServiceProvider
    implements DeferrableProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->app->withServices($services ==> {
            $services->singleton<BroadcastManager>(
                $container ==>
                    new BroadcastManager($container, self::config($container)),
            );
            $services->singleton<
                BroadcasterContract,
            >($container ==> $container->get<BroadcastManager>()->connection());
            $services->bind<BroadcastingFactory>(
                $container ==> $container->get<BroadcastManager>(),
            );
        });
    }

    // Get the services provided by the provider.
    <<__Override>>
    public function provides(): vec<class<nonnull>> {
        return vec[
            BroadcastManager::class,
            BroadcastingFactory::class,
            BroadcasterContract::class,
        ];
    }

    // The broadcasting config, checked key by key: config is untyped.
    private static function config(Container $container): BroadcastingConfig {
        $result = shape();
        if (!$container->bound<Config>()) return $result;
        $config = $container->get<Config>()->get('broadcasting');
        if (!($config is KeyedContainer<_, _>)) return $result;
        $default = $config['default'] ?? null;
        if ($default is string) $result['default'] = $default;
        $connections = $config['connections'] ?? null;
        if ($connections is KeyedContainer<_, _>) {
            $result['connections'] = dict[];
            foreach ($connections as $name => $connection) {
                if ($name is string && $connection is KeyedContainer<_, _>)
                    $result['connections'][$name] =
                        self::connection($connection);
            }
        }
        return $result;
    }

    private static function connection(
        KeyedContainer<arraykey, mixed> $config,
    ): BroadcastConnectionConfig {
        $result = shape();
        $string = (string $key) ==> {
            $value = $config[$key] ?? null;
            return $value is string ? $value : null;
        };
        $bool = (string $key) ==> {
            $value = $config[$key] ?? null;
            return $value is bool ? $value : null;
        };
        $number = (string $key) ==> {
            $value = $config[$key] ?? null;
            return $value is num ? $value : null;
        };
        $value = $string('driver');
        if ($value is nonnull) $result['driver'] = $value;
        $value = $string('key');
        if ($value is nonnull) $result['key'] = $value;
        $value = $string('secret');
        if ($value is nonnull) $result['secret'] = $value;
        $value = $string('app_id');
        if ($value is nonnull) $result['app_id'] = $value;
        $value = $string('restHost');
        if ($value is nonnull) $result['restHost'] = $value;
        $value = $string('url');
        if ($value is nonnull) $result['url'] = $value;
        $value = $string('public_url');
        if ($value is nonnull) $result['public_url'] = $value;
        $value = $string('publish_secret');
        if ($value is nonnull) $result['publish_secret'] = $value;
        $value = $string('subscribe_secret');
        if ($value is nonnull) $result['subscribe_secret'] = $value;
        $value = $string('algorithm');
        if ($value is nonnull) $result['algorithm'] = $value;
        $value = $string('publish_algorithm');
        if ($value is nonnull) $result['publish_algorithm'] = $value;
        $value = $string('subscribe_algorithm');
        if ($value is nonnull) $result['subscribe_algorithm'] = $value;
        $value = $string('topic_prefix');
        if ($value is nonnull) $result['topic_prefix'] = $value;
        $value = $string('encryption_key');
        if ($value is nonnull) $result['encryption_key'] = $value;
        $value = $string('cookie_name');
        if ($value is nonnull) $result['cookie_name'] = $value;
        $value = $string('connection');
        if ($value is nonnull) $result['connection'] = $value;
        $value = $string('prefix');
        if ($value is nonnull) $result['prefix'] = $value;
        $flag = $bool('jsonp');
        if ($flag is nonnull) $result['jsonp'] = $flag;
        $flag = $bool('tls');
        if ($flag is nonnull) $result['tls'] = $flag;
        $flag = $bool('client_events');
        if ($flag is nonnull) $result['client_events'] = $flag;
        $port = $config['port'] ?? null;
        if ($port is int) $result['port'] = $port;
        $expiration = $number('publish_expiration');
        if ($expiration is nonnull) $result['publish_expiration'] = $expiration;
        $expiration = $number('subscribe_expiration');
        if ($expiration is nonnull)
            $result['subscribe_expiration'] = $expiration;
        $claims = $config['claims'] ?? null;
        if ($claims is KeyedContainer<_, _>) {
            $result['claims'] = dict[];
            foreach ($claims as $claim => $claimValue) {
                if ($claim is string) $result['claims'][$claim] = $claimValue;
            }
        }
        $options = $config['options'] ?? null;
        if ($options is KeyedContainer<_, _>) {
            $pusher = shape();
            $option = $options['host'] ?? null;
            if ($option is string) $pusher['host'] = $option;
            $option = $options['port'] ?? null;
            if ($option is int) $pusher['port'] = $option;
            $option = $options['scheme'] ?? null;
            if ($option is string) $pusher['scheme'] = $option;
            $option = $options['useTLS'] ?? null;
            if ($option is bool) $pusher['useTLS'] = $option;
            $option = $options['cluster'] ?? null;
            if ($option is string) $pusher['cluster'] = $option;
            $option = $options['base_path'] ?? null;
            if ($option is string) $pusher['base_path'] = $option;
            $result['options'] = $pusher;
        }
        return $result;
    }
}
