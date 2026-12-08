namespace Illuminate\Support;

use namespace HH\Lib\{C, Dict, Vec};
use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Foundation\Application;
use type Illuminate\Routing\RouteFileLoader;

<<__ConsistentConstruct>>
abstract class ServiceProvider {
    private vec<(function(): void)> $bootingCallbacks = vec[];
    private vec<(function(): void)> $bootedCallbacks = vec[];
    // Laravel's publish registry: source path => destination, per provider
    // class and per tag.
    public static dict<string, dict<string, string>> $publishes = dict[];
    public static dict<string, dict<string, string>> $publishGroups = dict[];
    private static keyset<string> $publishableMigrationPaths = keyset[];

    public function __construct(protected Application $app) {}

    public function isDeferred(): bool {
        return $this is DeferrableProvider;
    }

    public function when(): vec<class<nonnull>> {
        return vec[];
    }

    public function register(): void {}

    public function boot(): void {}

    public function booting((function(): void) $callback): void {
        $this->bootingCallbacks[] = $callback;
    }

    public function booted((function(): void) $callback): void {
        $this->bootedCallbacks[] = $callback;
    }

    public function callBootingCallbacks(): void {
        for ($i = 0; $i < C\count($this->bootingCallbacks); $i++) {
            $callback = $this->bootingCallbacks[$i];
            $callback();
        }
    }

    public function callBootedCallbacks(): void {
        for ($i = 0; $i < C\count($this->bootedCallbacks); $i++) {
            $callback = $this->bootedCallbacks[$i];
            $callback();
        }
    }

    // Services a deferred provider registers; DeferrableProvider overrides.
    public function provides(): vec<class<nonnull>> {
        return vec[];
    }

    // Runs $callback after T resolves, and now if T already resolved.
    protected function callAfterResolving<<<__Enforceable>> reify T as nonnull>(
        (function(T, \Illuminate\Container\Container): void) $callback,
    ): void {
        $this->app->afterResolving<T>($callback);
        if ($this->app->resolved<T>())
            $callback($this->app->make<T>(), $this->app->container());
    }

    // Merge the given configuration under $key, keeping the items already
    // set there, unless the configuration is cached. Laravel requires a
    // config file that returns the array; config here is code, so the
    // items are passed in.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function mergeConfigFrom(
        dict<arraykey, mixed> $items,
        string $key,
    ): void {
        if ($this->app->configurationIsCached()) return;
        $config = $this->app->make<\Illuminate\Config\Repository>();
        $current = $config->get($key, dict[]);
        $config->set(
            $key,
            Dict\merge(
                $items,
                $current is KeyedContainer<_, _>
                    ? self::keyed($current)
                    : dict[],
            ),
        );
    }

    // Like mergeConfigFrom(), but nested items are merged recursively, as
    // array_replace_recursive does.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function replaceConfigRecursivelyFrom(
        dict<arraykey, mixed> $items,
        string $key,
    ): void {
        if ($this->app->configurationIsCached()) return;
        $config = $this->app->make<\Illuminate\Config\Repository>();
        $current = $config->get($key, dict[]);
        $config->set(
            $key,
            self::replaceRecursive(
                $items,
                $current is KeyedContainer<_, _>
                    ? self::keyed($current)
                    : dict[],
            ),
        );
    }

    private static function keyed(
        KeyedContainer<arraykey, mixed> $items,
    ): dict<arraykey, mixed> {
        return dict($items);
    }

    private static function replaceRecursive(
        dict<arraykey, mixed> $base,
        dict<arraykey, mixed> $replacements,
    ): dict<arraykey, mixed> {
        foreach ($replacements as $key => $value) {
            $existing = $base[$key] ?? null;
            $base[$key] = $existing is KeyedContainer<_, _> &&
                $value is KeyedContainer<_, _>
                ? self::replaceRecursive(
                    self::keyed($existing),
                    self::keyed($value),
                )
                : $value;
        }
        return $base;
    }

    // Load the given routes unless routes are cached. Laravel requires a
    // routes file; route files are functions here, so the application runs
    // the loader with the router once it boots (at once if it has).
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function loadRoutesFrom(RouteFileLoader $routes): void {
        if (!$this->app->routesAreCached())
            $this->app->withRouteFiles(vec[$routes]);
    }

    // Register a view file namespace. An application copy under the view
    // path's vendor/<namespace> directory is searched first; there is no
    // view config, so Application::viewPath() stands in for
    // view.paths.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function loadViewsFrom(string $path, string $namespace): void {
        $this->callAfterResolving<\Illuminate\View\Factory>(($view, $_) ==> {
            $appPath = $this->app->viewPath('vendor/'.$namespace);
            if (\is_dir($appPath)) $view->addNamespace($namespace, $appPath);

            $view->addNamespace($namespace, $path);
        });
    }

    // Register migrations with the migrator. Laravel registers a migration
    // path; migrations are bin/migration manifest records here, so the
    // records are passed in.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function loadMigrationsFrom(
        vec<\HackCompat\Migration> $migrations,
    ): void {
        $this->callAfterResolving<\Illuminate\Database\Migrations\Migrator>(
            ($migrator, $_) ==> {
                $migrator->path($migrations);
            },
        );
    }

    // Register a translation file namespace, or a path without one.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function loadTranslationsFrom(
        string $path,
        ?string $namespace = null,
    ): void {
        $this->callAfterResolving<\Illuminate\Translation\Translator>(
            ($translator, $_) ==> {
                if ($namespace is null) $translator->addPath($path);
                else $translator->addNamespace($namespace, $path);
            },
        );
    }

    // Register a JSON translation file path.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function loadJsonTranslationsFrom(string $path): void {
        $this->callAfterResolving<\Illuminate\Translation\Translator>(
            ($translator, $_) ==> {
                $translator->addJsonPath($path);
            },
        );
    }

    // Register the package's custom Artisan commands when Artisan starts.
    // Laravel also takes class names (or one per argument); commands are
    // instances here, as Console\Application::resolveCommands() takes them.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function commands(vec<\Illuminate\Console\Command> $commands): void {
        \Illuminate\Console\Application::starting($artisan ==> {
            $artisan->resolveCommands($commands);
        });
    }

    // Get the default providers for a Laravel application.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function defaultProviders(): DefaultProviders {
        return new DefaultProviders();
    }

    // Start the provider's entry in the publish registry.
    protected function ensurePublishArrayInitialized(string $class): void {
        if (!C\contains_key(self::$publishes, $class))
            self::$publishes[$class] = dict[];
    }

    protected function publishes(
        dict<string, string> $paths,
        ?vec<string> $groups = null,
    ): void {
        $class = static::class;
        $this->ensurePublishArrayInitialized($class);
        self::$publishes[$class] =
            Dict\merge(self::$publishes[$class] ?? dict[], $paths);
        foreach ($groups ?? vec[] as $group)
            $this->addPublishGroup($group, $paths);
    }

    protected function publishesMigrations(
        dict<string, string> $paths,
        ?vec<string> $groups = null,
    ): void {
        $this->publishes($paths, $groups);
        foreach ($paths as $source => $_)
            self::$publishableMigrationPaths[] = $source;
    }

    protected function addPublishGroup(
        string $group,
        dict<string, string> $paths,
    ): void {
        self::$publishGroups[$group] =
            Dict\merge(self::$publishGroups[$group] ?? dict[], $paths);
    }

    public static function pathsToPublish(
        ?string $provider = null,
        ?string $group = null,
    ): dict<string, string> {
        $paths = self::pathsForProviderOrGroup($provider, $group);
        if ($paths is nonnull) return $paths;
        $all = dict[];
        foreach (self::$publishes as $published)
            $all = Dict\merge($all, $published);
        return $all;
    }

    protected static function pathsForProviderOrGroup(
        ?string $provider,
        ?string $group,
    ): ?dict<string, string> {
        if ($provider is nonnull && $group is nonnull)
            return self::pathsForProviderAndGroup($provider, $group);
        if ($group is nonnull)
            return self::$publishGroups[$group] ?? dict[];
        if ($provider is nonnull)
            return self::$publishes[$provider] ?? dict[];
        return null;
    }

    protected static function pathsForProviderAndGroup(
        string $provider,
        string $group,
    ): dict<string, string> {
        $provided = self::$publishes[$provider] ?? dict[];
        $grouped = self::$publishGroups[$group] ?? dict[];
        if (C\is_empty($provided) || C\is_empty($grouped)) return dict[];
        return Dict\filter_with_key(
            $provided,
            ($source, $_) ==> C\contains_key($grouped, $source),
        );
    }

    public static function publishableProviders(): vec<string> {
        return Vec\keys(self::$publishes);
    }

    public static function publishableMigrationPaths(): vec<string> {
        return vec(self::$publishableMigrationPaths);
    }

    public static function publishableGroups(): vec<string> {
        return Vec\keys(self::$publishGroups);
    }

    // The commands optimize and optimize:clear run for packages, by key.
    public static dict<string, string> $optimizeCommands = dict[];
    public static dict<string, string> $optimizeClearCommands = dict[];

    // The commands reload runs for packages, by key.
    public static dict<string, string> $reloadCommands = dict[];

    // Register commands that should run on "optimize" or "optimize:clear".
    // The key defaults to the provider's class name without its namespace
    // and "ServiceProvider", in kebab case.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function optimizes(
        ?string $optimize = null,
        ?string $clear = null,
        ?string $key = null,
    ): void {
        $key = $this->getProviderKey($key);

        if ($optimize is nonnull && $optimize !== '')
            self::$optimizeCommands[$key] = $optimize;

        if ($clear is nonnull && $clear !== '')
            self::$optimizeClearCommands[$key] = $clear;
    }

    // Register a command that should run on "reload".
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function reloads(string $reload, ?string $key = null): void {
        self::$reloadCommands[$this->getProviderKey($key)] = $reload;
    }

    // Get a short descriptive key for the current service provider: the
    // class name without its namespace and "ServiceProvider", in kebab case.
    protected function getProviderKey(?string $key = null): string {
        if ($key is null) {
            $class = \HH\Lib\Str\split(nameof static, '\\');
            $base = $class[C\count($class) - 1];
            $key = \HH\Lib\Str\trim(\HH\Lib\Str\lowercase(
                Str::kebab(Str::before($base, 'ServiceProvider')),
            ));
            if ($key === '') $key = $base;
        }
        return $key;
    }
}
