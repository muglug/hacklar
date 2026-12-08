namespace Illuminate\Auth;

use namespace HH\Lib\Dict;
use type Hacklar\{BrowserAuth, Executor, RequestUserGuard};
use type Illuminate\Contracts\Auth\{Factory, Guard, UserProvider};
use type Illuminate\Contracts\Hashing\Hasher;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Http\Request;

type AuthGuardConfig =
    shape('driver' => string, ?'provider' => string, ?'login' => ?string);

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
        $this->configuredGuard($default);
        $this->selectionKey = 'auth.guard.'.\Illuminate\Support\Str::uuid();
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
                return new DatabaseUserProvider(
                    $connection,
                    $hasher,
                    $config['table'],
                    $config['identifier'] ?? 'id',
                    $config['password'] ?? 'password',
                    $config['lookup'] ?? null,
                );
            });
    }

    public function withEloquentProviders<TFields>(
        Executor $connection,
        Hasher $hasher,
        dict<string, EloquentUserProviderConfig<TFields, TUser>> $providers,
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
                    return
                        new EloquentUserProvider($connection, $hasher, $config);
                invariant(
                    $previous is nonnull,
                    'Missing Eloquent auth provider configuration',
                );
                return $previous($name);
            });
    }

    public function withSessionDriver(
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

    private function configuredGuard(string $name): AuthGuardConfig {
        $config = $this->config[$name] ?? null;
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

    private function resolve(string $name): Guard<TUser> {
        $config = $this->configuredGuard($name);
        $driver = $config['driver'];
        $create = $this->drivers[$driver] ?? null;
        if ($create is nonnull)
            return $create(
                $name,
                $this->createUserProvider($config['provider'] ?? null),
            );
        if ($driver === 'session')
            return $this->createSessionDriver($name, $config);
        throw new \InvalidArgumentException(
            'Auth driver ['.$driver.'] for guard ['.$name.'] is not defined.',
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

    public function createUserProvider(
        ?string $provider = null,
    ): ?UserProvider<TUser> {
        $name = $provider ?? $this->getDefaultUserProvider();
        if ($name is null) return null;
        $driver = $this->providers[$name] ?? null;
        if ($driver is null) return null;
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
