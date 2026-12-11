namespace Illuminate\Foundation;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Contracts\Console\Kernel as ConsoleKernelContract;
use type Illuminate\Contracts\Foundation\MaintenanceMode;
use type Illuminate\Contracts\Http\Kernel as HttpKernel;
use type Illuminate\Encryption\EncryptionServiceProvider;
use type Illuminate\Foundation\Bootstrap\{
    BootProviders,
    RegisterFacades,
    RegisterProviders,
};
use type Illuminate\Foundation\Configuration\ApplicationBuilder;
use type Illuminate\Foundation\Configuration\Middleware;
use type Illuminate\Console\CommandRouteLoader;
use type Illuminate\Foundation\Console\Kernel as ConsoleKernel;
use type Illuminate\Foundation\Http\Kernel;
use type Illuminate\Foundation\Http\Middleware\PreventRequestsDuringMaintenance;
use type Illuminate\Pagination\PaginationState;
use type Illuminate\Pipeline\Pipeline;
use type Illuminate\Routing\{RouteFileLoader, RouteFileRegistrar};
use type Illuminate\Support\ServiceProvider;
use type Illuminate\Validation\ValidationException;
use type Hacklar\Bootstrapper;
use type Hacklar\{
    DeferredEventActivation,
    DeferredProviderEventContext,
    HttpLifecycleEvents,
    MaintenanceModeEvents,
    MaintenanceModeView,
    ModelEventDispatcherContext,
    ModelEvents,
};

case type Provider = ServiceProvider | class<ServiceProvider>;
type DeferredProviderEvent = (int, class<ServiceProvider>);

final class Application
    extends \Illuminate\Container\Container
    implements
        \Illuminate\Contracts\Foundation\Application,
        \Illuminate\Contracts\Foundation\CachesConfiguration,
        \Illuminate\Contracts\Foundation\CachesRoutes {

    public \Illuminate\Foundation\Exceptions\Handler $errors;
    private string $basePath;
    private \Illuminate\Routing\Router $routes;
    private ?\Laravel\Tracing\Telemetry $telemetry = null;
    private ?\Illuminate\Http\Middleware\HandleCors $cors = null;
    private ?(function(): ?\Illuminate\Http\Response) $maintenance = null;
    private vec<string> $maintenanceExcept = vec[];
    private keyset<string> $healthPaths = keyset[];
    private vec<\HackCompat\MiddlewareEntry> $middleware = vec[];
    private dict<string, ServiceProvider> $serviceProviders = dict[];
    private vec<string> $providerOrder = vec[];
    private ?ProviderRepository $providerRepository = null;
    private ?string $providerManifestCachePath = null;
    private vec<class<ServiceProvider>> $configuredProviders = vec[];
    private vec<class<ServiceProvider>> $packageProviders = vec[];
    private int $nextConfiguredProvider = 0;
    private int $nextPackageProvider = 0;
    private bool $registeringConfiguredProviders = false;
    private dict<string, class<ServiceProvider>> $deferredServices = dict[];
    private dict<string, dict<string, DeferredProviderEvent>>
        $deferredEventProviders = dict[];
    private vec<(function(Application): void)> $registeredCallbacks = vec[];
    private int $nextRegisteredCallback = 0;
    private keyset<string> $loadingDeferredProviders = keyset[];
    private dict<string, vec<(function(Application): void)>>
        $bootstrappingCallbacks = dict[];
    private dict<string, vec<(function(Application): void)>>
        $bootstrappedCallbacks = dict[];
    private bool $hasBeenBootstrapped = false;
    private bool $bootstrappingHttp = false;
    private keyset<string> $bootedProviders = keyset[];
    private vec<(function(Application): void)> $bootingCallbacks = vec[];
    private vec<(function(Application): void)> $bootedCallbacks = vec[];
    private int $nextBootingCallback = 0;
    private bool $booting = false;
    private bool $booted = false;
    private vec<CommandRouteLoader> $commandRouteFiles = vec[];
    private vec<RouteFileLoader> $routeFiles = vec[];
    private int $nextRouteFile = 0;
    private bool $loadingRouteFiles = false;
    private vec<(function(): Awaitable<void>)> $terminatingCallbacks = vec[];
    const string VERSION = '13.45.0';
    private ?string $appPath = null;
    private ?string $bootstrapPath = null;
    private ?string $configPath = null;
    private ?string $databasePath = null;
    private ?string $langPath = null;
    private ?string $publicPath = null;
    private ?string $storagePath = null;
    private ?string $environmentPath = null;
    private string $environmentFile = '.env';
    private ?string $environment = null;
    private ?bool $isRunningInConsole = null;
    private string $locale = 'en';
    private string $fallbackLocale = 'en';
    private ?string $appNamespace = null;
    private vec<string> $absoluteCachePathPrefixes = vec['/', '\\'];
    private bool $mergeFrameworkConfiguration = true;

    public function __construct(
        ?string $basePath = null,
        ?\Illuminate\Foundation\Exceptions\Handler $errors = null,
    ) {
        $this->basePath =
            Str\trim_right($basePath ?? self::inferBasePath(), '\\/');
        $this->errors =
            $errors ?? new \Illuminate\Foundation\Exceptions\Handler();
        $this->routes = new \Illuminate\Routing\Router();
        $this->resolveEnvironmentUsing(
            $patterns ==> $this->environmentMatches($patterns),
        );
        $this->routes->setContainer($this);
        $this->registerBaseBindings();
        $this->registerBaseServiceProviders();
        $this->registerCoreContainerAliases();
    }

    // The newest application, and its container, are the global ones; the
    // application is bound under its class and contract.
    protected function registerBaseBindings(): void {
        static::setInstance($this);
        $this->instance<Application>($this);
        $this
            ->instance<\Illuminate\Contracts\Foundation\Application>($this);
        // Laravel binds the ExceptionHandler contract; the handler is the
        // application's errors property.
        $this->instance<\Illuminate\Foundation\Exceptions\Handler>(
            $this->errors,
        );
        // As Laravel's FoundationServiceProvider does: Uri::route() and its
        // siblings resolve the URL generator, and this router, when called.
        \Illuminate\Support\Uri::setUrlGeneratorResolver(
            () ==> tuple(
                $this->get<\Illuminate\Routing\UrlGenerator>(),
                $this->routes,
            ),
        );
    }

    // Laravel registers its event, log, context and routing providers; the
    // base services here are the lifecycle event hubs, the maintenance
    // driver and the HTTP and console kernels.
    protected function registerBaseServiceProviders(): void {
        $this
            ->singleton<HttpLifecycleEvents>($_ ==> new HttpLifecycleEvents());
        $this->singleton<ModelEvents>($_ ==> new ModelEvents());
        $this
            ->singleton<MaintenanceMode>($_ ==> new ArrayMaintenanceMode());
        $this->singleton<MaintenanceModeEvents>(
            $_ ==> new MaintenanceModeEvents(),
        );
        $this->singleton<\HackCompat\Foundation\FoundationEvents>(
            $_ ==> new \HackCompat\Foundation\FoundationEvents(),
        );
        $this->singleton<Kernel>($_ ==> new Kernel($this));
        $this->singleton<Artisan>($services ==> {
            $console = new Artisan();
            $view = $services->bound<MaintenanceModeView>()
                ? $services->get<MaintenanceModeView>()
                : null;
            (new \Illuminate\Foundation\Providers\ArtisanServiceProvider($this))
                ->registerCommands($console, $view);
            if ($services->bound<\Illuminate\Cache\CacheManager>()) {
                $cache = $services->get<\Illuminate\Cache\CacheManager>();
                (
                    new \Illuminate\Cache\Console\ClearCommand(
                        $cache,
                        new \Illuminate\Filesystem\Filesystem(),
                        $this->storagePath('framework/cache'),
                    )
                )->register($console);
                (new \Illuminate\Cache\Console\ForgetCommand($cache))
                    ->register($console);
                (new \Illuminate\Cache\Console\PruneStaleTagsCommand($cache))
                    ->register($console);
            }
            return $console;
        });
        $this->singleton<ConsoleKernel>(
            $services ==> new ConsoleKernel(
                () ==> $services->get<Artisan>(),
                null,
                $this,
            ),
        );
    }

    // The contracts resolve to the kernels. Laravel aliases its string
    // service names; services here are keyed by type.
    public function registerCoreContainerAliases(): void {
        $this
            ->bind<HttpKernel>($services ==> $services->get<Kernel>());
        $this->bind<ConsoleKernelContract>(
            $services ==> $services->get<ConsoleKernel>(),
        );
    }

    // The global application, created on first use as Laravel's is.
    // Laravel's inherited getInstance() returns whatever container was set;
    // here it is typed as the application, and a new application is made
    // when the global container is not one.
    <<__Override>>
    public static function getInstance(): Application {
        $instance = self::$instance;
        if ($instance is Application) return $instance;
        // The constructor makes the new application the global one.
        return new Application();
    }

    // Runs the console kernel for the arguments and terminates it; the exit
    // status. Laravel writes to a ConsoleOutput; the kernel writes to
    // standard output here.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function handleCommand(vec<string> $input): Awaitable<int> {
        $kernel = $this->make<ConsoleKernelContract>();
        $status = await $kernel->handle($input);
        await $kernel->terminate($input, $status);
        return $status;
    }

    // Laravel's LoadConfiguration merges the framework's base config files
    // unless this is off. Configuration is typed code here and nothing
    // merges it, so the flag is only recorded.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function shouldMergeFrameworkConfiguration(): bool {
        return $this->mergeFrameworkConfiguration;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function dontMergeFrameworkConfiguration(): this {
        $this->mergeFrameworkConfiguration = false;
        return $this;
    }

    // Runs the callback once the environment file has been loaded.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function afterLoadingEnvironment(
        (function(Application): void) $callback,
    ): void {
        $this->afterBootstrapping(
            \Illuminate\Foundation\Bootstrap\LoadEnvironmentVariables::class,
            $callback,
        );
    }
    // Hack-only: the application is its own container, as in Laravel.
    public static function configure(
        ?string $basePath = null,
        ?\Illuminate\Foundation\Exceptions\Handler $errors = null,
    ): ApplicationBuilder {
        return new ApplicationBuilder(new self($basePath, $errors));
    }

    public static function inferBasePath(): string {
        foreach (vec['_ENV', '_SERVER'] as $name) {
            $global = \HH\global_get($name);
            if ($global is dict<_, _>) {
                $configured = $global['APP_BASE_PATH'] ?? null;
                if ($configured is string) return $configured;
            }
        }
        $configured = \getenv('APP_BASE_PATH');
        if ($configured is string) return $configured;
        $current = \getcwd();
        return $current is string
            ? $current
            : \dirname(\dirname(\dirname(__DIR__)));
    }

    public function basePath(string $path = ''): string {
        if ($path === '') return $this->basePath;
        return $this->basePath.
            \DIRECTORY_SEPARATOR.
            Str\trim_left($path, \DIRECTORY_SEPARATOR);
    }

    public function setBasePath(string $basePath): this {
        $this->basePath = Str\trim_right($basePath, '\\/');
        return $this;
    }

    public function joinPaths(string $basePath, string $path = ''): string {
        return $path !== ''
            ? $basePath.
            \DIRECTORY_SEPARATOR.
            Str\trim_left($path, \DIRECTORY_SEPARATOR)
            : $basePath;
    }

    public function path(string $path = ''): string {
        return
            $this->joinPaths($this->appPath ?? $this->basePath('app'), $path);
    }

    public function useAppPath(string $path): this {
        $this->appPath = $path;
        return $this;
    }

    public function bootstrapPath(string $path = ''): string {
        return $this->joinPaths(
            $this->bootstrapPath ?? $this->basePath('bootstrap'),
            $path,
        );
    }

    public function useBootstrapPath(string $path): this {
        $this->bootstrapPath = $path;
        return $this;
    }

    public function configPath(string $path = ''): string {
        return $this->joinPaths(
            $this->configPath ?? $this->basePath('config'),
            $path,
        );
    }

    public function useConfigPath(string $path): this {
        $this->configPath = $path;
        return $this;
    }

    public function databasePath(string $path = ''): string {
        return $this->joinPaths(
            $this->databasePath ?? $this->basePath('database'),
            $path,
        );
    }

    public function useDatabasePath(string $path): this {
        $this->databasePath = $path;
        return $this;
    }

    public function langPath(string $path = ''): string {
        return
            $this->joinPaths($this->langPath ?? $this->basePath('lang'), $path);
    }

    public function useLangPath(string $path): this {
        $this->langPath = $path;
        return $this;
    }

    public function publicPath(string $path = ''): string {
        return $this->joinPaths(
            $this->publicPath ?? $this->basePath('public'),
            $path,
        );
    }

    public function usePublicPath(string $path): this {
        $this->publicPath = $path;
        return $this;
    }

    // LARAVEL_STORAGE_PATH in $_ENV or $_SERVER moves the default.
    public function storagePath(string $path = ''): string {
        $configured = $this->storagePath;
        if ($configured is null) {
            foreach (vec['_ENV', '_SERVER'] as $name) {
                $global = \HH\global_get($name);
                $value = $global is dict<_, _>
                    ? ($global['LARAVEL_STORAGE_PATH'] ?? null)
                    : null;
                if ($value is string) {
                    $configured = $value;
                    break;
                }
            }
        }
        return
            $this->joinPaths($configured ?? $this->basePath('storage'), $path);
    }

    public function useStoragePath(string $path): this {
        $this->storagePath = $path;
        return $this;
    }

    public function resourcePath(string $path = ''): string {
        return $this->joinPaths($this->basePath('resources'), $path);
    }

    // Laravel reads the first configured view path; views live in
    // resources/views here.
    public function viewPath(string $path = ''): string {
        return $this->joinPaths($this->resourcePath('views'), $path);
    }

    public function environmentPath(): string {
        return $this->environmentPath ?? $this->basePath;
    }

    public function useEnvironmentPath(string $path): this {
        $this->environmentPath = $path;
        return $this;
    }

    public function loadEnvironmentFrom(string $file): this {
        $this->environmentFile = $file;
        return $this;
    }

    public function environmentFile(): string {
        return $this->environmentFile;
    }

    public function environmentFilePath(): string {
        return $this->joinPaths(
            $this->environmentPath(),
            $this->environmentFile(),
        );
    }

    public function version(): string {
        return self::VERSION;
    }

    // The environment name, from APP_ENV unless detectEnvironment set it.
    // Laravel's environment(...$patterns) check is currentEnvironmentIs.
    public function environment(): string {
        $environment = $this->environment;
        if ($environment is null) {
            $configured = \getenv('APP_ENV');
            $environment = $configured is string && $configured !== ''
                ? $configured
                : 'production';
            $this->environment = $environment;
        }
        return $environment;
    }

    public function detectEnvironment((function(): string) $callback): string {
        $environment = $callback();
        $this->environment = $environment;
        return $environment;
    }

    private function environmentMatches(vec<string> $patterns): bool {
        $environment = $this->environment();
        return C\any(
            $patterns,
            $pattern ==> \preg_match(
                '#^'.
                Str\replace(\preg_quote($pattern, '#') as string, '\\*', '.*').
                '$#u',
                $environment,
            ) ===
                1,
        );
    }

    public function isLocal(): bool {
        return $this->environment() === 'local';
    }

    public function isProduction(): bool {
        return $this->environment() === 'production';
    }

    public function runningUnitTests(): bool {
        return $this->environment() === 'testing';
    }

    public function runningInConsole(): bool {
        $running = $this->isRunningInConsole;
        if ($running is null) {
            $configured = \getenv('APP_RUNNING_IN_CONSOLE');
            $running = $configured is string
                ? \filter_var($configured, \FILTER_VALIDATE_BOOLEAN) === true
                : \php_sapi_name() === 'cli';
            $this->isRunningInConsole = $running;
        }
        return $running;
    }

    // Laravel reads config('app.debug'); configuration here is typed per
    // service, so the application reads APP_DEBUG.
    public function hasDebugModeEnabled(): bool {
        $debug = \getenv('APP_DEBUG');
        return $debug is string &&
            \filter_var($debug, \FILTER_VALIDATE_BOOLEAN) === true;
    }

    public function runningConsoleCommand(string ...$commands): bool {
        if (!$this->runningInConsole()) return false;
        $argv = \HH\global_get('argv');
        $command =
            $argv is vec<_> || $argv is dict<_, _> ? \HH\idx($argv, 1) : null;
        return $command is string && C\contains($commands, $command);
    }

    public function abort(
        int $code,
        string $message = '',
        dict<string, string> $headers = dict[],
    ): noreturn {
        throw new \Hacklar\HttpError($code, $message, $headers);
    }

    // The application namespace from composer.json's PSR-4 map.
    public function getNamespace(): string {
        $namespace = $this->appNamespace;
        if ($namespace is nonnull) return $namespace;
        $file = $this->basePath('composer.json');
        $contents = \is_file($file) ? \file_get_contents($file) : null;
        $composer = $contents is string
            ? \json_decode($contents, true, 512, \JSON_FB_HACK_ARRAYS)
            : null;
        $autoload =
            $composer is dict<_, _> ? $composer['autoload'] ?? null : null;
        $map = $autoload is dict<_, _> ? $autoload['psr-4'] ?? null : null;
        $app = \realpath($this->path());
        if ($map is dict<_, _>) {
            foreach ($map as $prefix => $paths) {
                foreach ($paths is vec<_> ? $paths : vec[$paths] as $path) {
                    if (!($path is string) || !($prefix is string)) continue;
                    if (
                        $app is string &&
                        \realpath($this->basePath($path)) === $app
                    ) {
                        $this->appNamespace = $prefix;
                        return $prefix;
                    }
                }
            }
        }
        throw new \RuntimeException('Unable to detect application namespace.');
    }

    public function getCachedConfigPath(): string {
        return
            $this->normalizeCachePath('APP_CONFIG_CACHE', 'cache/config.php');
    }

    public function configurationIsCached(): bool {
        return \is_file($this->getCachedConfigPath());
    }

    public function getCachedRoutesPath(): string {
        return $this->normalizeCachePath(
            'APP_ROUTES_CACHE',
            'cache/routes-v7.php',
        );
    }

    public function routesAreCached(): bool {
        return \is_file($this->getCachedRoutesPath());
    }

    public function getCachedEventsPath(): string {
        return
            $this->normalizeCachePath('APP_EVENTS_CACHE', 'cache/events.php');
    }

    public function eventsAreCached(): bool {
        return \is_file($this->getCachedEventsPath());
    }

    public function getCachedPackagesPath(): string {
        return $this->normalizeCachePath(
            'APP_PACKAGES_CACHE',
            'cache/packages.php',
        );
    }

    public function getBootstrapProvidersPath(): string {
        return $this->bootstrapPath('providers.php');
    }

    public function addAbsoluteCachePathPrefix(string $prefix): this {
        $this->absoluteCachePathPrefixes[] = $prefix;
        return $this;
    }

    // An environment override, absolute or under the base path, or the
    // default under the bootstrap path.
    protected function normalizeCachePath(
        string $key,
        string $default,
    ): string {
        $configured = \getenv($key);
        if (!($configured is string) || $configured === '')
            return $this->bootstrapPath($default);
        return C\any(
            $this->absoluteCachePathPrefixes,
            $prefix ==> Str\starts_with($configured, $prefix),
        )
            ? $configured
            : $this->basePath($configured);
    }

    public function getLocale(): string {
        return $this->locale;
    }

    public function currentLocale(): string {
        return $this->getLocale();
    }

    // Sets the locale, and the translator's when one is resolved, and
    // dispatches LocaleUpdated, as Laravel does. Laravel also writes
    // app.locale; configuration here is typed per service.
    public function setLocale(string $locale): void {
        $previous = $this->locale;
        $this->locale = $locale;
        if ($this->resolved<\Illuminate\Translation\Translator>())
            $this
                ->get<\Illuminate\Translation\Translator>()
                ->setLocale($locale);
        \HH\Asio\join(
            (
                new \Illuminate\Foundation\Events\LocaleUpdated(
                    $locale,
                    $previous,
                )
            )
                ->dispatch(),
        );
    }

    public function isLocale(string $locale): bool {
        return $this->getLocale() === $locale;
    }

    public function getFallbackLocale(): string {
        return $this->fallbackLocale;
    }

    public function setFallbackLocale(string $fallbackLocale): void {
        $this->fallbackLocale = $fallbackLocale;
    }

    public function getLoadedProviders(): dict<string, bool> {
        return Dict\map($this->serviceProviders, $_ ==> true);
    }

    public function providerIsLoaded(string $provider): bool {
        return C\contains_key($this->serviceProviders, $provider);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Preserve fluent reconfiguration on running applications. */
    // The callback's result is ignored, so it may end in instance(), which
    // returns the instance as in Laravel.
    public function withServices(
        (function(\Illuminate\Container\Container): mixed) $register,
    ): this {
        $register($this);
        return $this;
    }

    public function runWithEvents<T>((function(): T) $callback): T {
        return DeferredProviderEventContext::withApplication($this, $callback);
    }

    public function runWithModelEvents<T>((function(): T) $callback): T {
        return $this->runWithEvents(
            () ==> ModelEventDispatcherContext::resolveUsing(
                () ==> $this->get<ModelEvents>()->dispatcher,
                $callback,
            ),
        );
    }

    public function bootstrapWith(
        vec<class<Bootstrapper>> $bootstrappers,
    ): void {
        $this->runWithEvents(() ==> {
            $this->hasBeenBootstrapped = true;
            foreach ($bootstrappers as $bootstrapper) {
                $name = \HH\class_to_classname($bootstrapper);
                foreach (
                    $this->bootstrappingCallbacks[$name] ?? vec[] as $callback
                )
                    $callback($this);
                (new $bootstrapper())->bootstrap($this);
                foreach (
                    $this->bootstrappedCallbacks[$name] ?? vec[] as $callback
                )
                    $callback($this);
            }
        });
    }

    public function beforeBootstrapping(
        class<Bootstrapper> $bootstrapper,
        (function(Application): void) $callback,
    ): void {
        $name = \HH\class_to_classname($bootstrapper);
        $this->bootstrappingCallbacks[$name] ??= vec[];
        $this->bootstrappingCallbacks[$name][] = $callback;
    }

    public function afterBootstrapping(
        class<Bootstrapper> $bootstrapper,
        (function(Application): void) $callback,
    ): void {
        $name = \HH\class_to_classname($bootstrapper);
        $this->bootstrappedCallbacks[$name] ??= vec[];
        $this->bootstrappedCallbacks[$name][] = $callback;
    }

    public function hasBeenBootstrapped(): bool {
        return $this->hasBeenBootstrapped;
    }

    public function configureProviderManifestCache(string $path): void {
        invariant(
            $this->providerRepository is null,
            'Configure the provider manifest cache before registering providers',
        );
        invariant($path !== '', 'Provider manifest cache path is empty');
        $this->providerManifestCachePath =
            Str\starts_with($path, '/') ? $path : $this->basePath($path);
    }

    public function getCachedServicesPath(): ?string {
        return $this->providerManifestCachePath;
    }

    public function configureProviders(
        vec<class<ServiceProvider>> $providers,
    ): void {
        $this->configuredProviders =
            Vec\concat($this->configuredProviders, $providers);
    }

    public function configurePackageProviders(
        vec<class<ServiceProvider>> $providers,
    ): void {
        $this->packageProviders =
            Vec\concat($this->packageProviders, $providers);
    }

    public function addDeferredServices(
        class<ServiceProvider> $provider,
        vec<class<nonnull>> $services,
    ): void {
        foreach ($services as $service) {
            $this->addDeferredServiceName(
                $provider,
                ProviderRepository::className($service),
            );
        }
    }

    public function addDeferredServiceName(
        class<ServiceProvider> $provider,
        ProviderClassName $service,
    ): void {
        $this->deferredServices[$service] = $provider;
    }

    public function addDeferredProviderEvents(
        class<ServiceProvider> $provider,
        vec<class<nonnull>> $events,
    ): void {
        $this->addDeferredProviderEventNames(
            $provider,
            Vec\map($events, $event ==> ProviderRepository::className($event)),
        );
    }

    public function addDeferredProviderEventNames(
        class<ServiceProvider> $provider,
        vec<ProviderClassName> $events,
    ): void {
        $providerName = (string)\HH\class_to_classname($provider);
        $position = DeferredProviderEventContext::reservePosition();
        foreach ($events as $event) {
            $this->deferredEventProviders[$event] ??= dict[];
            $this->deferredEventProviders[$event][$providerName] ??=
                tuple($position, $provider);
        }
    }

    public function deferredEventActivations(
        mixed $event,
    ): vec<DeferredEventActivation> {
        if (C\is_empty($this->deferredEventProviders) || !\is_object($event))
            return vec[];

        $eventName = (string)\get_class($event);
        $providers = $this->deferredEventProviders[$eventName] ?? dict[];
        $interfaces = \class_implements($eventName, false);
        if ($interfaces is dict<_, _>) {
            foreach ($interfaces as $name => $_interface) {
                if ($name is int) continue;
                foreach (
                    $this->deferredEventProviders[$name] ?? dict[] as
                        $providerName => $registration
                ) {
                    $providers[$providerName] ??= $registration;
                }
            }
        }

        $activations = vec[];
        foreach ($providers as $name => list($position, $provider)) {
            $activations[] = tuple($position, () ==> {
                if (!C\contains($this->loadingDeferredProviders, $name))
                    $this->registerDeferredProvider($provider);
            });
        }
        return $activations;
    }

    public function getDeferredServices(
    ): dict<string, class<ServiceProvider>> {
        return $this->deferredServices;
    }

    public function isDeferredService(class<nonnull> $service): bool {
        return C\contains_key(
            $this->deferredServices,
            (string)\HH\class_to_classname($service),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setDeferredServices(
        dict<string, class<ServiceProvider>> $services,
    ): void {
        $this->deferredServices = $services;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function removeDeferredServices(vec<string> $services): void {
        foreach ($services as $service)
            unset($this->deferredServices[$service]);
    }

    // Loads the provider deferred for the service unless the service is
    // already registered; the container calls this before resolving.
    <<__Override>>
    protected function loadDeferredProviderIfNeeded(string $abstract): void {
        if (C\contains_key($this->deferredServices, $abstract))
            $this->loadDeferredService($abstract);
    }

    public function loadDeferredProvider(class<nonnull> $service): void {
        $this->loadDeferredService((string)\HH\class_to_classname($service));
    }

    public function loadDeferredProviders(): void {
        foreach ($this->deferredServices as $key => $_provider) {
            $this->loadDeferredService($key);
        }
    }

    <<__Override>>
    protected function hasDeferredBinding(string $key): bool {
        $provider = $this->deferredServices[$key] ?? null;
        return $provider is nonnull &&
            !C\contains(
                $this->loadingDeferredProviders,
                (string)\HH\class_to_classname($provider),
            );
    }

    private function loadDeferredService(string $key): void {
        $provider = $this->deferredServices[$key] ?? null;
        if ($provider is nonnull) $this->registerDeferredProvider($provider);
    }

    // Registers a deferred provider now (and boots it with the
    // application). The service it was deferred for, when given, stops
    // being deferred; every other trigger of the provider is removed once
    // it registers.
    public function registerDeferredProvider(
        class<ServiceProvider> $provider,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $service = null,
    ): void {
        if ($service is nonnull) unset($this->deferredServices[$service]);
        $name = (string)\HH\class_to_classname($provider);
        invariant(
            !C\contains($this->loadingDeferredProviders, $name),
            'Circular deferred provider dependency %s',
            $name,
        );

        if ($this->getProvider($provider) is nonnull) {
            $this->removeDeferredProviderTriggers($provider);
            return;
        }

        // Nested activations commit together if this registration succeeds.
        $deferredServices = $this->deferredServices;
        $deferredEventProviders = $this->deferredEventProviders;
        $registeredCallbacks = $this->registeredCallbacks;
        $nextRegisteredCallback = $this->nextRegisteredCallback;
        $serviceProviders = $this->serviceProviders;
        $providerOrder = $this->providerOrder;
        $bootedProviders = $this->bootedProviders;
        $bootstrappingCallbacks = $this->bootstrappingCallbacks;
        $bootstrappedCallbacks = $this->bootstrappedCallbacks;
        $bootingCallbacks = $this->bootingCallbacks;
        $bootedCallbacks = $this->bootedCallbacks;
        $configuredProviders = $this->configuredProviders;
        $providerManifestCachePath = $this->providerManifestCachePath;
        $nextConfiguredProvider = $this->nextConfiguredProvider;
        $packageProviders = $this->packageProviders;
        $nextPackageProvider = $this->nextPackageProvider;
        $this->loadingDeferredProviders[] = $name;
        try {
            DeferredProviderEventContext::transaction($this, () ==> {
                $this->registerBindings(() ==> {
                    $this->register($provider);
                    if (!$this->isBooted()) {
                        $this->booting($_app ==> {
                            if (!C\contains($this->bootedProviders, $name)) {
                                $this->bootProvider(
                                    $this->serviceProviders[$name],
                                );
                            }
                        });
                    }
                    $this->removeDeferredProviderTriggers($provider);
                });
            });
        } catch (\Throwable $failure) {
            $this->deferredServices = $deferredServices;
            $this->deferredEventProviders = $deferredEventProviders;
            $this->registeredCallbacks = $registeredCallbacks;
            $this->nextRegisteredCallback = $nextRegisteredCallback;
            $this->serviceProviders = $serviceProviders;
            $this->providerOrder = $providerOrder;
            $this->bootedProviders = $bootedProviders;
            $this->bootstrappingCallbacks = $bootstrappingCallbacks;
            $this->bootstrappedCallbacks = $bootstrappedCallbacks;
            $this->bootingCallbacks = $bootingCallbacks;
            $this->bootedCallbacks = $bootedCallbacks;
            $this->configuredProviders = $configuredProviders;
            $this->providerManifestCachePath = $providerManifestCachePath;
            $this->nextConfiguredProvider = $nextConfiguredProvider;
            $this->packageProviders = $packageProviders;
            $this->nextPackageProvider = $nextPackageProvider;
            throw $failure;
        } finally {
            unset($this->loadingDeferredProviders[$name]);
        }
    }

    private function removeDeferredProviderTriggers(
        class<ServiceProvider> $provider,
    ): void {
        foreach ($this->deferredServices as $service => $candidate) {
            if ($candidate === $provider)
                unset($this->deferredServices[$service]);
        }

        $providerName = (string)\HH\class_to_classname($provider);
        foreach ($this->deferredEventProviders as $event => $providers) {
            if (!C\contains_key($providers, $providerName)) continue;
            unset($providers[$providerName]);
            if (C\is_empty($providers))
                unset($this->deferredEventProviders[$event]);
            else $this->deferredEventProviders[$event] = $providers;
        }
    }

    public function registered((function(Application): void) $callback): void {
        $this->registeredCallbacks[] = $callback;
    }

    public function registerConfiguredProviders(): void {
        $this->runWithEvents(() ==> $this->registerPendingProviders());
    }

    private function registerPendingProviders(): void {
        if ($this->registeringConfiguredProviders) return;
        $this->registeringConfiguredProviders = true;
        try {
            while (true) {
                while (
                    $this->nextConfiguredProvider <
                        C\count($this->configuredProviders) ||
                    $this->nextPackageProvider <
                        C\count($this->packageProviders)
                ) {
                    $this->registerProviderBatch();
                }

                $callback =
                    $this->registeredCallbacks[$this->nextRegisteredCallback] ??
                    null;
                if ($callback is null) break;
                $callback($this);
                $this->nextRegisteredCallback++;
            }
        } finally {
            $this->registeringConfiguredProviders = false;
        }
    }

    private function registerProviderBatch(): void {
        $configured =
            Vec\drop($this->configuredProviders, $this->nextConfiguredProvider);
        $packages =
            Vec\drop($this->packageProviders, $this->nextPackageProvider);
        // The framework and application packages can share the Hacklar namespace.
        list($framework, $application) = Vec\partition(
            $configured,
            $provider ==> $provider === EncryptionServiceProvider::class,
        );
        $this->providerRepository ??= new ProviderRepository(
            $this,
            new \Illuminate\Filesystem\Filesystem(),
            $this->getCachedServicesPath(),
        );
        $repository = $this->providerRepository;
        $repository->load(
            Vec\concat($framework, $packages, $application),
            $this->nextConfiguredProvider === 0 &&
                $this->nextPackageProvider === 0,
        );
        $this->nextConfiguredProvider += C\count($configured);
        $this->nextPackageProvider += C\count($packages);
    }

    public function register(
        Provider $provider,
        bool $force = false,
    ): ServiceProvider {
        $registered = $this->getProvider($provider);
        if ($registered is nonnull && !$force) return $registered;

        $instance = $provider is ServiceProvider
            ? $provider
            : $this->resolveProvider($provider);
        $instance->register();
        $name = \get_class($instance);
        $this->markAsRegistered($instance);
        if ($registered is null) $this->providerOrder[] = $name;
        unset($this->bootedProviders[$name]);
        if ($this->isBooted()) $this->bootProvider($instance);
        return $instance;
    }

    protected function markAsRegistered(ServiceProvider $provider): void {
        $this->serviceProviders[\get_class($provider)] = $provider;
    }

    public function getProvider(Provider $provider): ?ServiceProvider {
        $name = $provider is ServiceProvider
            ? \get_class($provider)
            : \HH\class_to_classname($provider);
        return $this->serviceProviders[$name] ?? null;
    }

    public function getProviders(
        Provider $provider,
    ): dict<string, ServiceProvider> {
        $name = $provider is ServiceProvider
            ? \get_class($provider)
            : \HH\class_to_classname($provider);
        return Dict\filter_with_key(
            $this->serviceProviders,
            ($registered, $instance) ==>
                $registered === $name || \is_subclass_of($instance, $name),
        );
    }

    public function resolveProvider(
        class<ServiceProvider> $provider,
    ): ServiceProvider {
        return new $provider($this);
    }

    public function isBooted(): bool {
        return $this->booted;
    }

    public function booting((function(Application): void) $callback): void {
        $this->bootingCallbacks[] = $callback;
    }

    public function booted((function(Application): void) $callback): void {
        if ($this->isBooted()) $callback($this);
        else $this->bootedCallbacks[] = $callback;
    }

    public function boot(): void {
        $this->runWithEvents(() ==> $this->bootApplication());
    }

    // Laravel passes the list by reference so callbacks added while it runs
    // also fire; the booting loop does that here, and the booted callbacks
    // are fired once.
    protected function fireAppCallbacks(
        vec<(function(Application): void)> $callbacks,
    ): void {
        foreach ($callbacks as $callback)
            $callback($this);
    }

    private function bootApplication(): void {
        if (
            $this->isBooted() ||
            $this->booting ||
            $this->registeringConfiguredProviders ||
            !C\is_empty($this->loadingDeferredProviders)
        ) return;
        $this->booting = true;
        try {
            $this->registerConfiguredProviders();
            while (
                $this->nextBootingCallback < C\count($this->bootingCallbacks)
            ) {
                $callback = $this->bootingCallbacks[$this->nextBootingCallback];
                $callback($this);
                $this->nextBootingCallback++;
                $this->registerConfiguredProviders();
            }
            for ($i = 0; $i < C\count($this->providerOrder); $i++) {
                $name = $this->providerOrder[$i];
                if (!C\contains($this->bootedProviders, $name))
                    $this->bootProvider($this->serviceProviders[$name]);
            }
            $this->loadRouteFiles();
            $this->booted = true;
            $this->fireAppCallbacks($this->bootedCallbacks);
        } finally {
            $this->booting = false;
        }
    }

    protected function bootProvider(ServiceProvider $provider): void {
        $provider->callBootingCallbacks();
        $provider->boot();
        $provider->callBootedCallbacks();
        $this->bootedProviders[] = \get_class($provider);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Preserve fluent reconfiguration on running applications. */
    public function withRouting(
        (function(
            \Illuminate\Routing\Router,
            \Illuminate\Container\Container,
        ): void) $register,
    ): this {
        $register($this->routes, $this);
        return $this;
    }

    public function withCommandRouteFiles(
        vec<CommandRouteLoader> $loaders,
    ): void {
        foreach ($loaders as $loader) {
            if (!C\contains($this->commandRouteFiles, $loader))
                $this->commandRouteFiles[] = $loader;
        }
    }

    public function loadNextCommandRoute(Artisan $artisan, int $index): bool {
        $pending = $this->commandRouteFiles;
        $loader = $pending[$index] ?? null;
        if ($loader is null) return false;

        try {
            $artisan->loadCommandRoute($loader, $this);
        } catch (\Throwable $failure) {
            $this->commandRouteFiles = $pending;
            throw $failure;
        }
        return true;
    }

    public function withRouteFiles(vec<RouteFileLoader> $files): void {
        $this->routeFiles = Vec\concat($this->routeFiles, $files);
        if ($this->isBooted()) $this->loadRouteFiles();
    }

    private function loadRouteFiles(): void {
        if (
            $this->loadingRouteFiles ||
            $this->nextRouteFile >= C\count($this->routeFiles)
        ) return;

        $this->loadingRouteFiles = true;
        $registrar = new RouteFileRegistrar($this->routes);
        try {
            while ($this->nextRouteFile < C\count($this->routeFiles)) {
                $pending = $this->routeFiles;
                try {
                    $registrar->register($pending[$this->nextRouteFile], $this);
                } catch (\Throwable $failure) {
                    $this->routeFiles = $pending;
                    throw $failure;
                }
                $this->nextRouteFile++;
            }
        } finally {
            $this->loadingRouteFiles = false;
        }
    }

    private function bootstrapPendingRoutes(): void {
        if (
            $this->booting ||
            $this->loadingRouteFiles ||
            $this->nextRouteFile >= C\count($this->routeFiles)
        ) return;
        if ($this->isBooted()) $this->loadRouteFiles();
        else $this->bootstrapHttp();
    }

    public function route(
        string $name,
        dict<string, string> $parameters = dict[],
        bool $absolute = true,
    ): string {
        $this->bootstrapPendingRoutes();
        return $this
            ->get<\Illuminate\Routing\UrlGenerator>()
            ->route($this->routes, $name, $parameters, $absolute);
    }

    public function action(
        \Illuminate\Contracts\Routing\UrlControllerAction $action,
        dict<string, string> $parameters = dict[],
        bool $absolute = true,
    ): string {
        $this->bootstrapPendingRoutes();
        return $this
            ->get<\Illuminate\Routing\UrlGenerator>()
            ->action($this->routes, $action, $parameters, $absolute);
    }

    public function signedRoute(
        string $name,
        dict<string, string> $parameters,
        int $expires,
        dict<string, string> $query = dict[],
        bool $absolute = true,
    ): string {
        $this->bootstrapPendingRoutes();
        return $this
            ->get<\Illuminate\Routing\UrlGenerator>()
            ->signedRoute(
                $this->routes,
                $name,
                $parameters,
                new \DateTimeImmutable('@'.(string)$expires),
                $absolute,
                $query,
            );
    }

    public function router(): \Illuminate\Routing\Router {
        return $this->routes;
    }

    public function getGlobalMiddleware(): vec<\HackCompat\MiddlewareEntry> {
        return $this->middleware;
    }

    public function setGlobalMiddleware(
        vec<\HackCompat\MiddlewareEntry> $middleware,
    ): void {
        $this->middleware = $middleware;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Preserve fluent reconfiguration on running applications. */
    public function withMiddleware(\HackCompat\MiddlewareEntry $middleware): this {
        $this->middleware[] = $middleware;
        return $this;
    }

    public function configureMaintenance(
        (function(): ?\Illuminate\Http\Response) $response,
    ): void {
        $this->maintenance = $response;
    }

    public function configureMaintenanceMode(
        MaintenanceMode $mode,
        vec<string> $except,
    ): void {
        $this->instance<MaintenanceMode>($mode);
        $this->maintenanceExcept = $except;
    }

    public function maintenanceMode(): MaintenanceMode {
        return $this->get<MaintenanceMode>();
    }

    public function maintenanceExcludedPaths(): vec<string> {
        return Vec\concat($this->maintenanceExcept, $this->healthPaths);
    }

    public async function isDownForMaintenance(): Awaitable<bool> {
        if (await $this->maintenanceMode()->active()) return true;
        $legacy = $this->maintenance;
        return $legacy is nonnull && $legacy() is nonnull;
    }

    public function exemptHealthPath(string $path): void {
        $this->healthPaths[] = $path;
    }

    public function configureMiddleware(
        (function(Middleware): void) $configure,
    ): void {
        $middleware = new Middleware($this->middleware);
        $configure($middleware);
        $this->middleware = $middleware->getGlobalMiddleware();
        foreach ($middleware->getMiddlewareAliases() as $name => $handler)
            $this->routes->aliasMiddleware($name, $handler);
        foreach ($middleware->getMiddlewareGroups() as $name => $group)
            $this->routes->middlewareGroup($name, $group);
        $this->routes->configureMiddlewarePriority(
            $middleware->getMiddlewarePriority(),
            $middleware->getMiddlewarePriorityAppends(),
            $middleware->getMiddlewarePriorityPrepends(),
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Preserve fluent reconfiguration on running applications. */
    public function withCors(\Illuminate\Http\Middleware\HandleCors $cors): this {
        $this->cors = $cors;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Preserve fluent reconfiguration on running applications. */
    public function withTelemetry(\Laravel\Tracing\Telemetry $telemetry): this {
        $this->telemetry = $telemetry;
        return $this;
    }

    public function routes(): vec<\Illuminate\Routing\Route> {
        $this->bootstrapPendingRoutes();
        return $this->routes->getRoutes()->getRoutes();
    }
    // Whether middleware is disabled (the testing withoutMiddleware()).
    public function shouldSkipMiddleware(): bool {
        return $this
            ->bound<\HackCompat\Foundation\MiddlewareDisabled>();
    }

    public function terminating((function(): Awaitable<void>) $callback): this {
        $this->terminatingCallbacks[] = $callback;
        return $this;
    }

    public function terminate(): Awaitable<void> {
        return $this->runWithModelEvents(async () ==> {
            // Application-scoped registrations may change while a callback awaits.
            $callbacks = $this->terminatingCallbacks;
            foreach ($callbacks as $callback) {
                await $callback();
            }
        });
    }

    public function handleRequest(
        \Illuminate\Http\Request $request,
    ): Awaitable<void> {
        return $this->runWithRequest($request, async () ==> {
            $kernel = $this->get<HttpKernel>();
            $response = await $kernel->handle($request);
            await $response->sendAsync();
            await $kernel->terminate($request, $response);
        });
    }

    public function handle(
        \Illuminate\Http\Request $request,
    ): Awaitable<\Illuminate\Http\Response> {
        return $this->runWithRequest(
            $request,
            () ==> $this->handleHttpRequest($request),
        );
    }

    public function runWithRequest<T>(
        \Illuminate\Http\Request $request,
        (function(): Awaitable<T>) $callback,
        bool $canDefer = true,
    ): Awaitable<T> {
        return $this->runWithModelEvents(
            () ==> PaginationState::resolveUsing(
                $request,
                () ==> \Hacklar\AfterResponseContext::withCallbacks(
                    $canDefer ? $request->afterResponseCallbacks : null,
                    $failure ==> {
                        $this->errors->report($request, $failure);
                    },
                    $callback,
                ),
            ),
        );
    }

    private async function handleHttpRequest(
        \Illuminate\Http\Request $request,
    ): Awaitable<\Illuminate\Http\Response> {
        try {
            $this->bootstrapHttp();
        } catch (\Throwable $error) {
            return await $this->errors->handleAsync($request, $error);
        } finally {
            // Laravel's middleware.disable binding, set by the testing
            // withoutMiddleware(), skips every middleware.
            if ($this->shouldSkipMiddleware())
                $request->middlewareStack->disable();
            // The given middleware withoutMiddleware($middleware) disables.
            if ($this->bound<\HackCompat\Foundation\DisabledMiddleware>())
                $request->middlewareStack->exclude(
                    $this->routes->resolveMiddleware(
                        $this->get<\HackCompat\Foundation\DisabledMiddleware>()
                            ->entries(),
                    ),
                );
            $request->middlewareStack->selectGlobal($this->middleware);
        }
        if ($request->method === 'POST') {
            // Symfony's method override reads _method from the request
            // body, form or JSON.
            $method = $request->getContentTypeFormat() === 'form'
                ? ($request->form['_method'] ?? null)
                : $request->input('_method');
            if (
                $method is string &&
                C\contains(
                    keyset['PUT', 'PATCH', 'DELETE'],
                    \HH\Lib\Str\uppercase($method),
                )
            ) {
                $request->method = \HH\Lib\Str\uppercase($method);
            } else if (
                $method is string &&
                $method !== '' &&
                \preg_match('/^[A-Z]++$/D', \HH\Lib\Str\uppercase($method)) !==
                    1
            ) {
                // Symfony rejects an invalid method override as a
                // suspicious operation, which Laravel renders as a 400.
                return await $this->errors->handleAsync(
                    $request,
                    new \Hacklar\HttpError(400, 'Bad request.'),
                );
            }
        }
        $telemetry = $this->telemetry;
        $reply = $telemetry is null
            ? $this->handleCors($request)
            : $telemetry->handle($request, $r ==> $this->handleCors($r));
        $response = await $reply;
        if ($request->method === 'HEAD') $response->withoutBody();
        return $response;
    }

    public function bootstrapHttp(): void {
        if ($this->bootstrappingHttp) return;
        if ($this->hasBeenBootstrapped() && $this->isBooted()) {
            $this->loadRouteFiles();
            return;
        }
        $this->bootstrappingHttp = true;
        try {
            $this->bootstrapWith(vec[
                RegisterFacades::class,
                RegisterProviders::class,
                BootProviders::class,
            ]);
            if ($this->isBooted()) $this->loadRouteFiles();
        } finally {
            $this->bootstrappingHttp = false;
        }
    }

    private function handleCors(
        \Illuminate\Http\Request $request,
    ): Awaitable<\Illuminate\Http\Response> {
        $cors = $this->cors;
        return $cors is null
            ? $this->dispatch($request)
            : $cors->handle($request, $r ==> $this->dispatch($r));
    }

    private async function dispatch(
        \Illuminate\Http\Request $request,
    ): Awaitable<\Illuminate\Http\Response> {
        try {
            if (C\contains($this->healthPaths, $request->path))
                return await $this->dispatchRoutes($request);

            $maintenance = $this->maintenance;
            if ($maintenance is nonnull) {
                $response = $maintenance();
                if ($response is nonnull) return $response;
            }

            $check = new PreventRequestsDuringMaintenance(
                $this,
                $this->maintenanceExcept,
            );
            return await $check->handle(
                $request,
                $r ==> $this->dispatchRoutes($r),
            );
        } catch (\Throwable $error) {
            return await $this->errors->handleAsync($request, $error);
        }
    }

    private function dispatchRoutes(
        \Illuminate\Http\Request $request,
    ): Awaitable<\Illuminate\Http\Response> {
        return (
            new Pipeline<\Illuminate\Http\Request, \Illuminate\Http\Response>()
        )
            ->send($request)
            ->through($request->middlewareStack->globalHandlers())
            ->then($r ==> {
                $r->middlewareStack = $request->middlewareStack;
                return $this->routes->dispatch(
                    $r,
                    (
                        \Illuminate\Http\Request $request,
                        ValidationException $error,
                    ) ==> $this->errors
                        ->renderValidationRedirect($request, $error),
                    ($request, $error) ==>
                        $this->errors->handleAsync($request, $error),
                );
            });
    }
}
