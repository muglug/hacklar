namespace Hacklar\Auth;

use type Hacklar\{Identifiers, RequestUserGuard};
use type Hacklar\Contracts\Auth\{Factory, Guard, UserProvider};
use type Hacklar\Http\Request;

type AuthGuardConfig = shape('driver' => string, ?'provider' => string);

final class AuthManager<<<__Enforceable>> reify TUser as nonnull>
    implements Factory<TUser> {
    private dict<string, Guard<TUser>> $guards = dict[];
    private dict<string, (function(string, ?UserProvider<TUser>): Guard<TUser>)>
        $drivers = dict[];
    private dict<string, (function(string): UserProvider<TUser>)>
        $providerDrivers = dict[];
    private string $selectionKey;
    private ?(function(Request, ?string): Awaitable<?TUser>) $resolver = null;

    public function __construct(
        private string $default,
        private dict<string, AuthGuardConfig> $config,
        private dict<string, string> $providers = dict[],
        private ?string $defaultProvider = null,
    ) {
        $this->configuredGuard($default);
        $this->selectionKey = 'auth.guard.'.Identifiers::uuid4();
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

    private function resolve(string $name): Guard<TUser> {
        $config = $this->configuredGuard($name);
        $driver = $config['driver'];
        $create = $this->drivers[$driver] ?? null;
        if ($create is null)
            throw new \InvalidArgumentException(
                'Auth driver ['.
                $driver.
                '] for guard ['.
                $name.
                '] is not defined.',
            );
        return $create(
            $name,
            $this->createUserProvider($config['provider'] ?? null),
        );
    }

    public function getDefaultDriver(?Request $request = null): string {
        if ($request is null) return $this->default;
        $selected = $request->context->get($this->selectionKey);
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
