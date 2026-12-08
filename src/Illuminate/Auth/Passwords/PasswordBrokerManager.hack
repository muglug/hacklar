namespace Illuminate\Auth\Passwords;

use namespace HH\Lib\Str;
use type Illuminate\Auth\Events\PasswordResetLinkSent;
use type Illuminate\Contracts\Auth\{
    CanResetPassword,
    PasswordBrokerFactory,
    UserProvider,
};
use type Illuminate\Contracts\Hashing\Hasher;
use type Illuminate\Database\ConnectionResolverInterface;
use type Illuminate\Events\Dispatcher;

// One entry of Laravel's auth.passwords configuration.
type PasswordBrokerConfig = shape(
    ?'driver' => string,
    ?'provider' => string,
    ?'table' => string,
    ?'connection' => string,
    ?'store' => string,
    ?'expire' => int,
    ?'throttle' => int,
);

/**
 * Laravel's PasswordBrokerManager. Laravel reads auth.passwords, app.key
 * and the auth, db, cache, hash and events services from the application;
 * here the constructor takes the broker configuration, the default broker
 * name, the key and those services, with the auth manager's
 * createUserProvider() as a callback. Laravel forwards other calls to the
 * default broker with __call; sendResetLink() and reset() are forwarded
 * explicitly.
 */
final class PasswordBrokerManager<TUser as CanResetPassword>
    implements PasswordBrokerFactory<TUser> {
    private dict<string, PasswordBroker<TUser>> $brokers = dict[];

    public function __construct(
        private dict<string, PasswordBrokerConfig> $config,
        private string $default,
        private (function(?string): ?UserProvider<TUser>) $providers,
        private Hasher $hasher,
        private string $key,
        private ?ConnectionResolverInterface $db = null,
        private ?\Illuminate\Contracts\Cache\Factory $cache = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        private ?Dispatcher<PasswordResetLinkSent<TUser>> $events = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        private int $timeboxDuration = 200000,
    ) {}

    public function broker(?string $name = null): PasswordBroker<TUser> {
        $name =
            $name is null || $name === '' ? $this->getDefaultDriver() : $name;
        $broker = $this->brokers[$name] ?? null;
        if ($broker is null) {
            $broker = $this->resolve($name);
            $this->brokers[$name] = $broker;
        }
        return $broker;
    }

    // Resolve the given broker.
    protected function resolve(string $name): PasswordBroker<TUser> {
        $config = $this->getConfig($name);
        if ($config is null)
            throw new \InvalidArgumentException(
                'Password resetter ['.$name.'] is not defined.',
            );
        $users = ($this->providers)($config['provider'] ?? null);
        invariant(
            $users is nonnull,
            'Password resetter [%s] has no user provider.',
            $name,
        );
        return new PasswordBroker<TUser>(
            $this->createTokenRepository($config),
            $users,
            $this->events,
            null,
            $this->timeboxDuration,
        );
    }

    // Create a token repository instance based on the given configuration.
    protected function createTokenRepository(
        PasswordBrokerConfig $config,
    ): TokenRepositoryInterface {
        $key = $this->key;
        if (Str\starts_with($key, 'base64:'))
            $key = (string)\base64_decode(Str\slice($key, 7));
        $expires = ($config['expire'] ?? 60) * 60;
        $throttle = $config['throttle'] ?? 0;
        if (($config['driver'] ?? null) === 'cache') {
            $cache = $this->cache;
            invariant(
                $cache is nonnull,
                'Cache password brokers need a cache.',
            );
            return new CacheTokenRepository(
                $cache->store($config['store'] ?? null),
                $this->hasher,
                $key,
                $expires,
                $throttle,
            );
        }
        $db = $this->db;
        invariant(
            $db is nonnull,
            'Database password brokers need a connection resolver.',
        );
        return new DatabaseTokenRepository(
            $db->connection($config['connection'] ?? null),
            $this->hasher,
            $config['table'] ?? 'password_reset_tokens',
            $key,
            $expires,
            $throttle,
        );
    }

    // The password broker configuration.
    protected function getConfig(string $name): ?PasswordBrokerConfig {
        return $this->config[$name] ?? null;
    }

    // The default password broker name.
    public function getDefaultDriver(): string {
        return $this->default;
    }

    // Set the default password broker name.
    public function setDefaultDriver(string $name): void {
        $this->default = $name;
    }

    // Send a password reset link through the default broker.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function sendResetLink(
        dict<string, string> $credentials,
        ?(function(TUser, string): Awaitable<?string>) $callback = null,
    ): Awaitable<string> {
        return $this->broker()->sendResetLink($credentials, $callback);
    }

    // Reset a password through the default broker.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function reset(
        dict<string, string> $credentials,
        (function(TUser, string): Awaitable<void>) $callback,
    ): Awaitable<string> {
        return $this->broker()->reset($credentials, $callback);
    }
}
