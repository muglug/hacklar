namespace Illuminate\Contracts\Foundation;

use type Illuminate\Foundation\Application as Concrete;
use type Illuminate\Foundation\Provider;
use type Illuminate\Support\ServiceProvider;

/**
 * Laravel's application contract: the container contract plus the paths,
 * environment, providers and boot lifecycle. Services are keyed by type
 * argument, as on the container contract. The environment name and the
 * maintenance check come from HackCompat\Foundation\ApplicationEnvironment,
 * which the scheduler's fakes and a console without a Foundation
 * application implement on their own. environment() returns the name;
 * Laravel's also matches patterns, which is environmentMatches() on the
 * concrete application. Providers are instances or class names, the boot
 * callbacks receive the concrete application, and terminating() takes an
 * async callback.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's application contract. */
interface Application
    extends
        \Illuminate\Contracts\Container\Container,
        \HackCompat\Foundation\ApplicationEnvironment {
    public function version(): string;

    public function basePath(string $path = ''): string;

    public function bootstrapPath(string $path = ''): string;

    public function configPath(string $path = ''): string;

    public function databasePath(string $path = ''): string;

    public function langPath(string $path = ''): string;

    public function publicPath(string $path = ''): string;

    public function resourcePath(string $path = ''): string;

    public function storagePath(string $path = ''): string;

    public function runningInConsole(): bool;

    public function runningUnitTests(): bool;

    public function hasDebugModeEnabled(): bool;

    public function maintenanceMode(): MaintenanceMode;

    public function registerConfiguredProviders(): void;

    public function register(
        Provider $provider,
        bool $force = false,
    ): ServiceProvider;

    public function registerDeferredProvider(
        class<ServiceProvider> $provider,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $service = null,
    ): void;

    public function resolveProvider(
        class<ServiceProvider> $provider,
    ): ServiceProvider;

    public function boot(): void;

    public function booting((function(Concrete): void) $callback): void;

    public function booted((function(Concrete): void) $callback): void;

    public function bootstrapWith(
        vec<class<\Hacklar\Bootstrapper>> $bootstrappers,
    ): void;

    public function getLocale(): string;

    public function getNamespace(): string;

    public function getProviders(
        Provider $provider,
    ): dict<string, ServiceProvider>;

    public function hasBeenBootstrapped(): bool;

    public function loadDeferredProviders(): void;

    public function setLocale(string $locale): void;

    public function shouldSkipMiddleware(): bool;

    public function terminating((function(): Awaitable<void>) $callback): this;

    public function terminate(): Awaitable<void>;
}
