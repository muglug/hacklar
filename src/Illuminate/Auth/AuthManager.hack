namespace Illuminate\Auth;

use namespace HH\Lib\Dict;
use type Hacklar\{BrowserAuth, Executor, RequestUserGuard};
use type Illuminate\Contracts\Auth\{Factory, Guard, UserProvider};
use type Illuminate\Contracts\Hashing\Hasher;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Http\Request;

// One guard of Laravel's auth.guards config. The token driver reads its
// input key, storage key and hash flag, as Laravel's does.
type AuthGuardConfig = shape(
    'driver' => string,
    ?'provider' => string,
    ?'login' => ?string,
    ?'input_key' => string,
    ?'storage_key' => string,
    ?'hash' => bool,
);

/**
 * Laravel's auth manager. Hack differences: the guards config is a typed
 * shape and the providers map a provider name to its driver; extend()
 * creators receive the guard name and user provider, as Hack closures
 * cannot be bound to the manager (so bindCallbackToSelf() is not ported);
 * guards take the request per call, so there is no application to set.
 */
final class AuthManager<<<__Enforceable>> reify TUser as nonnull>
    implements Factory<TUser> {
    private dict<string, Guard<TUser>> $guards = dict[];
    private dict<string, (function(string, ?UserProvider<TUser>): Guard<TUser>)>
        $drivers = dict[];
    private dict<string, (function(string): UserProvider<TUser>)>
        $providerDrivers = dict[];
    private string $selectionKey;
    private ?(function(Request, ?string): Awaitable<?TUser>) $resolver = null;
    private ?shape(
        'browser' => BrowserAuth,
        'principal' => (function(TUser): string),
        'events' => ?Dispatcher<SessionGuardEvent<TUser>>,
    ) $session = null;

    public function __construct(
        private string $default,
        private dict<string, AuthGuardConfig> $config,
        private dict<string, string> $providers = dict[],
        private ?string $defaultProvider = null,
    ) {
        $this->selectionKey = 'auth.guard.'.\Illuminate\Support\Str::uuid();
        $this->configuredGuard($default);
    }

    public static function database(
        Executor $connection,
        Hasher $hasher,
        string $default,
        dict<string, AuthGuardConfig> $guards,
        dict<string, DatabaseUserProviderConfig> $providers,
        ?string $defaultProvider = null,
        ?Dispatcher<SessionGuardEvent<GenericUser>> $events = null,
    ): AuthManager<GenericUser> {
        $manager = new AuthManager<GenericUser>(
            $default,
            $guards,
            Dict\map($providers, $_ ==> 'database'),
            $defaultProvider,
        );
        return $manager
            ->withSessionDriver(
                new BrowserAuth($connection),
                /* HAKANA_IGNORE[PossiblyInvalidArgument] The new manager has GenericUser as its explicit type argument. */
                (GenericUser $user) ==> $user->getAuthIdentifier(),
                $events,
            )
            ->provider('database', $name ==> {
                $config = $providers[$name] ?? null;
                invariant(
                    $config is nonnull,
                    'Missing database auth provider configuration',
                );
                return
                    self::createDatabaseProvider($connection, $hasher, $config);
            });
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

    public function withEloquentProviders<TFields, TUserRelations>(
        Executor $connection,
        Hasher $hasher,
        dict<string, EloquentUserProviderConfig<TFields, TUser, TUserRelations>>
            $providers,
        ?Dispatcher<SessionGuardEvent<TUser>> $events = null,
    ): this {
        foreach ($providers as $name => $_)
            $this->providers[$name] = 'eloquent';
        $previous = $this->providerDrivers['eloquent'] ?? null;
        return $this->withSessionDriver(
            new BrowserAuth($connection),
            (TUser $model) ==> EloquentUserProvider::identifier($model),
            $events,
        )
            ->provider('eloquent', $name ==> {
                $config = $providers[$name] ?? null;
                if ($config is nonnull)
                    return $this->createEloquentProvider(
                        $connection,
                        $hasher,
                        $config,
                    );
                invariant(
                    $previous is nonnull,
                    'Missing Eloquent auth provider configuration',
                );
                return $previous($name);
            });
    }

    private function withSessionDriver(
        BrowserAuth $browser,
        (function(TUser): string) $principal,
        ?Dispatcher<SessionGuardEvent<TUser>> $events = null,
    ): this {
        $this->session = shape(
            'browser' => $browser,
            'principal' => $principal,
            'events' => $events,
        );
        return $this;
    }

    public function createSessionDriver(
        string $name,
        AuthGuardConfig $config,
    ): SessionGuard<TUser> {
        $settings = $this->session;
        if ($settings is null)
            throw new \InvalidArgumentException(
                'The session auth driver requires a browser session store.',
            );
        $provider = $this->createUserProvider($config['provider'] ?? null);
        if ($provider is null)
            throw new \InvalidArgumentException(
                'Auth guard ['.$name.'] requires a user provider.',
            );
        $login =
            Shapes::keyExists($config, 'login') ? $config['login'] : '/login';
        $guard = SessionGuard::withProvider<TUser>(
            $settings['browser'],
            $provider,
            $settings['principal'],
            $login,
            $name,
        );
        $events = $settings['events'];
        if ($events is nonnull) $guard->setDispatcher($events);
        return $guard;
    }

    // Get the guard configuration.
    protected function getConfig(string $name): ?AuthGuardConfig {
        return $this->config[$name] ?? null;
    }

    private function configuredGuard(string $name): AuthGuardConfig {
        $config = $this->getConfig($name);
        if ($config is null)
            throw new \InvalidArgumentException(
                'Auth guard ['.$name.'] is not defined.',
            );
        return $config;
    }

    public function guard(
        ?string $name = null,
        ?Request $request = null,
    ): Guard<TUser> {
        $resolved = $name ?? $this->getDefaultDriver($request);
        $this->guards[$resolved] ??= $this->resolve($resolved);
        return $this->guards[$resolved];
    }

    public function sessionGuard(
        ?string $name = null,
        ?Request $request = null,
    ): SessionGuard<TUser> {
        $guard = $this->guard($name, $request);
        invariant(
            $guard is SessionGuard<TUser>,
            'The selected auth guard is not a session guard',
        );
        return $guard;
    }

    // Resolve the given guard.
    protected function resolve(string $name): Guard<TUser> {
        $config = $this->configuredGuard($name);
        $driver = $config['driver'];
        if (\HH\Lib\C\contains_key($this->drivers, $driver))
            return $this->callCustomCreator($name, $config);
        if ($driver === 'session')
            return $this->createSessionDriver($name, $config);
        if ($driver === 'token')
            return $this->createTokenDriver($name, $config);
        throw new \InvalidArgumentException(
            'Auth driver ['.$driver.'] for guard ['.$name.'] is not defined.',
        );
    }

    // Call a custom driver creator.
    protected function callCustomCreator(
        string $name,
        AuthGuardConfig $config,
    ): Guard<TUser> {
        return $this->drivers[$config['driver']](
            $name,
            $this->createUserProvider($config['provider'] ?? null),
        );
    }

    /**
     * Create a token based authentication guard: the token is read from
     * the request's input key, else its bearer token, and the user is
     * retrieved from the provider by the (optionally SHA-256 hashed) token
     * under the storage key, as Laravel's TokenGuard does. The user's
     * principal is the session driver's, or its auth identifier.
     */
    public function createTokenDriver(
        string $name,
        AuthGuardConfig $config,
    ): Guard<TUser> {
        $provider = $this->createUserProvider($config['provider'] ?? null);
        if ($provider is null)
            throw new \InvalidArgumentException(
                'Auth guard ['.$name.'] requires a user provider.',
            );
        $inputKey = $config['input_key'] ?? 'api_token';
        $storageKey = $config['storage_key'] ?? 'api_token';
        $hash = $config['hash'] ?? false;
        $principal = $this->session['principal'] ??
            (
                (TUser $user) ==> {
                    if ($user is \Illuminate\Contracts\Auth\Authenticatable)
                        return $user->getAuthIdentifier();
                    throw new \InvalidArgumentException(
                        'The token auth driver needs an Authenticatable user.',
                    );
                }
            );
        $retrieve = (string $token) ==> $provider->retrieveByCredentials(dict[
            $storageKey => $hash ? \hash('sha256', $token) as string : $token,
        ]);
        return new RequestUserGuard<TUser>(
            async $request ==> {
                $token = $request->input($inputKey);
                $token = $token is string && $token !== ''
                    ? $token
                    : $request->bearerToken();
                if ($token is null || $token === '') return null;
                return await $retrieve($token);
            },
            $principal,
            async $credentials ==> {
                $token = $credentials[$inputKey] ?? '';
                if ($token === '') return false;
                return (await $retrieve($token)) is nonnull;
            },
        );
    }

    public function getDefaultDriver(?Request $request = null): string {
        if ($request is null) return $this->default;
        $selected = $request->context->getHidden($this->selectionKey);
        return $selected is string ? $selected : $this->default;
    }

    public function shouldUse(Request $request, ?string $name): void {
        $selected = $name ?? $this->getDefaultDriver($request);
        $this->configuredGuard($selected);
        $request->context->set($this->selectionKey, $selected, true);
    }

    public function setDefaultDriver(string $name): void {
        $this->configuredGuard($name);
        $this->default = $name;
    }

    public function extend(
        string $driver,
        (function(string, ?UserProvider<TUser>): Guard<TUser>) $callback,
    ): this {
        $this->drivers[$driver] = $callback;
        return $this;
    }

    public function viaRequest(
        string $driver,
        (function(Request, ?UserProvider<TUser>): Awaitable<?TUser>) $callback,
        (function(TUser): string) $principal,
    ): this {
        return $this->extend(
            $driver,
            ($_name, $provider) ==> new RequestUserGuard<TUser>(
                $request ==> $callback($request, $provider),
                $principal,
            ),
        );
    }

    public function provider(
        string $name,
        (function(string): UserProvider<TUser>) $callback,
    ): this {
        $this->providerDrivers[$name] = $callback;
        return $this;
    }

    public function getDefaultUserProvider(): ?string {
        return $this->defaultProvider;
    }

    // Get the user provider configuration: its driver name.
    protected function getProviderConfiguration(?string $provider): ?string {
        $name = $provider ?? $this->getDefaultUserProvider();
        return $name is null ? null : $this->providers[$name] ?? null;
    }

    public function createUserProvider(
        ?string $provider = null,
    ): ?UserProvider<TUser> {
        $name = $provider ?? $this->getDefaultUserProvider();
        $driver = $this->getProviderConfiguration($provider);
        if ($name is null || $driver is null) return null;
        $create = $this->providerDrivers[$driver] ?? null;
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

    public function userResolver(): (function(
        Request,
        ?string,
    ): Awaitable<?TUser>) {
        return $this->resolver ??
            (
                (Request $request, ?string $name) ==>
                    $this->guard($name, $request)->user($request)
            );
    }

    public function resolveUsersUsing(
        (function(Request, ?string): Awaitable<?TUser>) $userResolver,
    ): this {
        $this->resolver = $userResolver;
        return $this;
    }

    public function hasResolvedGuards(): bool {
        return !\HH\Lib\C\is_empty($this->guards);
    }

    public function forgetGuards(): this {
        $this->guards = dict[];
        return $this;
    }
}
