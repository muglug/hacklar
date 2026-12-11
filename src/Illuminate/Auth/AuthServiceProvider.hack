namespace Illuminate\Auth;

use type Illuminate\Config\Repository as Config;
use type Illuminate\Container\Container;
use type Illuminate\Support\ServiceProvider;

/**
 * Laravel's Illuminate\Auth\AuthServiceProvider. Laravel binds "auth" to an
 * AuthManager that builds guards and user providers from the auth config,
 * and the Gate contract to a Gate over the current user. Hack differences:
 * - AuthManager is typed on its user class, so the manager here is
 *   AuthManager::database(), over GenericUser rows: its guards come from
 *   auth.guards and auth.defaults.guard, and its providers are the
 *   auth.providers entries whose driver is "database" (with their table,
 *   identifier, password and lookup columns), over the default database
 *   connection, bound as AuthManager<GenericUser> and as the Auth facade's
 *   AuthBinding, whose Factory<Authenticatable> takes a manager of any
 *   user class. An application with its own user class binds its manager
 *   (withEloquentProviders() for Eloquent users) as the AuthBinding.
 * - The gate is a Gate<mixed>, bound as the Gate facade's GateBinding,
 *   whose user is the principal a guard recorded on the current request.
 * - The Authenticatable binding and the request and events rebinding
 *   handlers are not registered: guards take the request per call, the
 *   user is resolved asynchronously, and the container has no rebinding.
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class AuthServiceProvider extends ServiceProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->registerAuthenticator();
        $this->registerAccessGate();
        $this->registerRequirePassword();
    }

    // Register the authenticator services.
    protected function registerAuthenticator(): void {
        $this->app->withServices($services ==> {
            $services->singleton<AuthManager<GenericUser>>(
                $container ==> AuthManager::database(
                    $container->get<\Illuminate\Database\DatabaseManager>()
                        ->connection(),
                    $container->get<\Illuminate\Contracts\Hashing\Hasher>(),
                    self::string($container, 'auth.defaults.guard') ?? 'web',
                    self::guards($container),
                    self::providers($container),
                    self::string($container, 'auth.defaults.provider'),
                ),
            );
            $services->singleton<\HackCompat\Support\Facades\AuthBinding>(
                $container ==> new \HackCompat\Support\Facades\AuthBinding(
                    $container->get<AuthManager<GenericUser>>(),
                ),
            );
        });
    }

    // Register the access gate service.
    protected function registerAccessGate(): void {
        $this->app->withServices($services ==> {
            $services->singleton<\HackCompat\Support\Facades\GateBinding>(
                $_ ==> new \HackCompat\Support\Facades\GateBinding(
                    new Access\Gate<mixed>(
                        () ==> \Illuminate\Pagination\PaginationState::request()
                            ?->principal,
                    ),
                ),
            );
        });
    }

    // Register a resolver for the RequirePassword middleware, with the
    // auth.password_timeout config.
    protected function registerRequirePassword(): void {
        $this->app->withServices($services ==> {
            $services->bind<Middleware\RequirePassword>(
                $container ==> new Middleware\RequirePassword(
                    $container->get<\Illuminate\Routing\Router>(),
                    $container->get<\Illuminate\Routing\UrlGenerator>(),
                    self::integer($container, 'auth.password_timeout'),
                ),
            );
        });
    }

    // auth.guards, checked key by key: config is untyped.
    private static function guards(
        Container $container,
    ): dict<string, AuthGuardConfig> {
        $guards = dict[];
        foreach (self::items($container, 'auth.guards') as $name => $config) {
            $driver = $config['driver'] ?? null;
            if (!($driver is string)) continue;
            $guard = shape('driver' => $driver);
            $provider = $config['provider'] ?? null;
            if ($provider is string) $guard['provider'] = $provider;
            $login = $config['login'] ?? null;
            if ($login is string) $guard['login'] = $login;
            $inputKey = $config['input_key'] ?? null;
            if ($inputKey is string) $guard['input_key'] = $inputKey;
            $storageKey = $config['storage_key'] ?? null;
            if ($storageKey is string) $guard['storage_key'] = $storageKey;
            $hash = $config['hash'] ?? null;
            if ($hash is bool) $guard['hash'] = $hash;
            $guards[$name] = $guard;
        }
        return $guards;
    }

    // The auth.providers entries with the database driver.
    private static function providers(
        Container $container,
    ): dict<string, DatabaseUserProviderConfig> {
        $providers = dict[];
        foreach (
            self::items($container, 'auth.providers') as $name => $config
        ) {
            $table = $config['table'] ?? null;
            if (
                ($config['driver'] ?? null) !== 'database' ||
                !($table is string)
            )
                continue;
            $provider = shape('table' => $table);
            $identifier = $config['identifier'] ?? null;
            if ($identifier is string) $provider['identifier'] = $identifier;
            $password = $config['password'] ?? null;
            if ($password is string) $provider['password'] = $password;
            $lookup = $config['lookup'] ?? null;
            if ($lookup is Traversable<_>) {
                $columns = keyset[];
                foreach ($lookup as $column) {
                    if ($column is string) $columns[] = $column;
                }
                $provider['lookup'] = $columns;
            }
            $providers[$name] = $provider;
        }
        return $providers;
    }

    private static function items(
        Container $container,
        string $key,
    ): dict<string, KeyedContainer<arraykey, mixed>> {
        if (!$container->bound<Config>()) return dict[];
        $items = $container->get<Config>()->get($key);
        if (!($items is KeyedContainer<_, _>)) return dict[];
        $result = dict[];
        foreach ($items as $name => $item) {
            if ($name is string && $item is KeyedContainer<_, _>)
                $result[$name] = $item;
        }
        return $result;
    }

    private static function integer(Container $container, string $key): ?int {
        if (!$container->bound<Config>()) return null;
        $value = $container->get<Config>()->get($key);
        return $value is int ? $value : null;
    }

    private static function string(Container $container, string $key): ?string {
        if (!$container->bound<Config>()) return null;
        $value = $container->get<Config>()->get($key);
        return $value is string ? $value : null;
    }
}
