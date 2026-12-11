namespace Illuminate\Filesystem;

use namespace HH\Lib\Str;
use type Illuminate\Config\Repository as Config;
use type Illuminate\Contracts\Filesystem\{
    Cloud,
    Factory,
    Filesystem as FilesystemContract,
};
use type Illuminate\Support\ServiceProvider;

/**
 * Laravel's Illuminate\Filesystem\FilesystemServiceProvider. Laravel's
 * "files" binding is the Filesystem class, "filesystem" is the
 * FilesystemManager class (and the Factory contract), "filesystem.disk" is
 * the Filesystem contract and "filesystem.cloud" the Cloud contract. The
 * manager adds each disk of filesystems.disks, built from its config when
 * first used. Laravel serves a local disk with "serve" through ServeFile
 * and ReceiveFile routes for its temporary URLs; here such a disk is
 * mounted at the path of its "url" (or /storage) and served by
 * FilesystemManager::publicResponse(), without signed URLs or uploads.
 * boot() checks, as Laravel's serveFiles() does, that no two served disks
 * share a mount path.
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class FilesystemServiceProvider extends ServiceProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->registerNativeFilesystem();
        $this->registerFlysystem();
    }

    // Bootstrap the filesystem services: each served disk needs a mount
    // path of its own.
    <<__Override>>
    public function boot(): void {
        $this->serveFiles();
    }

    // Laravel's serveFiles(): here the manager mounts the served disks, so
    // this only rejects two served disks at one URL.
    protected function serveFiles(): void {
        $disks = $this->app->bound<Config>()
            ? $this->app->get<Config>()->get('filesystems.disks')
            : null;
        if (!($disks is KeyedContainer<_, _>)) return;
        $served = dict[];
        foreach ($disks as $name => $config) {
            if (!($name is string && $config is KeyedContainer<_, _>))
                continue;
            $disk = dict[];
            foreach ($config as $key => $value)
                if ($key is string) $disk[$key] = $value;
            if (!$this->shouldServeFiles($disk)) continue;
            $uri = self::mount($disk);
            $existing = $served[$uri] ?? null;
            if ($existing is nonnull)
                throw new \InvalidArgumentException(
                    'The ['.
                    $name.
                    '] disk conflicts with the ['.
                    $existing.
                    '] disk at ['.
                    $uri.
                    ']. Each served disk must have a unique URL.',
                );
            $served[$uri] = $name;
        }
    }

    // Register the native filesystem implementation.
    protected function registerNativeFilesystem(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Filesystem>($_ ==> new Filesystem());
        });
    }

    // Register the driver based filesystem.
    protected function registerFlysystem(): void {
        $this->registerManager();
        $this->app->withServices($services ==> {
            $services->singleton<FilesystemContract>(
                $container ==> $container->get<FilesystemManager>()
                    ->disk(
                        self::setting(
                            $container,
                            'filesystems.default',
                            'local',
                        ),
                    ),
            );
            $services->singleton<Cloud>(
                $container ==> {
                    $manager = $container->get<FilesystemManager>();
                    $disk = $manager->disk($manager->getDefaultCloudDriver());
                    invariant($disk is Cloud, 'The cloud disk has no URLs');
                    return $disk;
                },
            );
        });
    }

    // Register the filesystem manager.
    protected function registerManager(): void {
        $this->app->withServices($services ==> {
            $services->singleton<FilesystemManager>($container ==> {
                $manager = new FilesystemManager(
                    self::setting($container, 'filesystems.default', 'local'),
                    Str\trim_right(
                        self::setting(
                            $container,
                            'app.url',
                            'http://localhost',
                        ),
                        '/',
                    ),
                    self::setting($container, 'filesystems.cloud', 's3'),
                );
                $disks = $container->bound<Config>()
                    ? $container->get<Config>()->get('filesystems.disks')
                    : null;
                if ($disks is KeyedContainer<_, _>) {
                    foreach ($disks as $name => $config) {
                        if (
                            !(
                                $name is string &&
                                $config is KeyedContainer<_, _>
                            )
                        )
                            continue;
                        $disk = dict[];
                        foreach ($config as $key => $value)
                            if ($key is string) $disk[$key] = $value;
                        $manager->add(
                            $name,
                            $m ==> $m->build($disk),
                            $this->shouldServeFiles($disk)
                                ? self::mount($disk)
                                : null,
                        );
                    }
                }
                return $manager;
            });
            $services->bind<Factory>(
                $container ==> $container->get<FilesystemManager>(),
            );
        });
    }

    // Determine if the disk is serveable.
    protected function shouldServeFiles(DiskConfig $config): bool {
        return ($config['driver'] ?? null) === 'local' &&
            ($config['serve'] ?? false) === true;
    }

    // The path a served disk is mounted at: its URL's path, or /storage.
    private static function mount(DiskConfig $config): string {
        $url = $config['url'] ?? null;
        if (!($url is string)) return '/storage';
        $path = \parse_url($url, \PHP_URL_PATH);
        $path = $path is string ? Str\trim_right($path, '/') : '';
        return $path === '' ? '/storage' : $path;
    }

    private static function setting(
        \Illuminate\Container\Container $container,
        string $key,
        string $default,
    ): string {
        if (!$container->bound<Config>()) return $default;
        $value = $container->get<Config>()->get($key);
        return $value is string && $value !== '' ? $value : $default;
    }
}
