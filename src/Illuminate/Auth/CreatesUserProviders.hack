namespace Illuminate\Auth;

use type Hacklar\Executor;
use type Illuminate\Contracts\Auth\UserProvider;
use type Illuminate\Contracts\Hashing\Hasher;

/**
 * Laravel's CreatesUserProviders, used by AuthManager. Laravel reads
 * auth.providers.<name> from the application's config; here the manager
 * is given each provider's driver name ($providers) and registers a typed
 * creator per driver (AuthManager::provider(), AuthManager::database()
 * and withEloquentProviders()), as a provider's typed config cannot come
 * from untyped config arrays.
 */
trait CreatesUserProviders<TUser as nonnull> {
    // The registered custom provider creators, by driver name.
    protected dict<string, (function(string): UserProvider<TUser>)>
        $customProviderCreators = dict[];

    // Hack-only: the driver of each configured provider (Laravel's
    // auth.providers.<name>.driver).
    protected dict<string, string> $providers = dict[];

    // Hack-only: Laravel's auth.defaults.provider.
    protected ?string $defaultProvider = null;

    public function createUserProvider(
        ?string $provider = null,
    ): ?UserProvider<TUser> {
        $name = $provider ?? $this->getDefaultUserProvider();
        $driver = $this->getProviderConfiguration($provider);
        if ($name is null || $driver is null) return null;
        $create = $this->customProviderCreators[$driver] ?? null;
        if ($create is null)
            throw new \InvalidArgumentException(
                'Auth provider driver ['.
                $driver.
                '] for provider ['.
                $name.
                '] is not defined.',
            );
        return $create($name);
    }

    // Get the user provider configuration: its driver name.
    protected function getProviderConfiguration(?string $provider): ?string {
        $name = $provider ?? $this->getDefaultUserProvider();
        return $name is null ? null : $this->providers[$name] ?? null;
    }

    // Create an instance of the database user provider.
    protected static function createDatabaseProvider(
        Executor $connection,
        Hasher $hasher,
        DatabaseUserProviderConfig $config,
    ): DatabaseUserProvider {
        return new DatabaseUserProvider(
            $connection,
            $hasher,
            $config['table'],
            $config['identifier'] ?? 'id',
            $config['password'] ?? 'password',
            $config['lookup'] ?? null,
        );
    }

    // Create an instance of the Eloquent user provider.
    protected function createEloquentProvider<TFields, TUserRelations>(
        Executor $connection,
        Hasher $hasher,
        EloquentUserProviderConfig<TFields, TUser, TUserRelations> $config,
    ): EloquentUserProvider<TFields, TUser, TUserRelations> {
        return new EloquentUserProvider($connection, $hasher, $config);
    }

    public function getDefaultUserProvider(): ?string {
        return $this->defaultProvider;
    }
}
