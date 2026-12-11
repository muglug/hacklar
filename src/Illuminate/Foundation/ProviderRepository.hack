namespace Illuminate\Foundation;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Support\ServiceProvider;

newtype ProviderClassName as string = string;

type ProviderManifest = shape(
    'providers' => vec<class<ServiceProvider>>,
    'eager' => vec<class<ServiceProvider>>,
    'deferred' => dict<ProviderClassName, class<ServiceProvider>>,
    'when' => vec<(class<ServiceProvider>, vec<ProviderClassName>)>,
);

/**
 * Laravel's provider repository. The manifest file is JSON rather than a
 * PHP file returning an array, as Hack cannot require generated code at
 * run time, and it is read only when its provider list matches the one
 * being loaded. The file is optional: one that is missing, too large, a
 * symlink or malformed is recompiled, and a failed write is ignored, where
 * Laravel throws when the cache directory isn't writable. Without a
 * manifest path the manifest is kept in memory only.
 */
final class ProviderRepository {
    const int MANIFEST_VERSION = 1;
    const int MAX_MANIFEST_BYTES = 1048576;

    private ?ProviderManifest $manifest = null;

    public function __construct(
        private Application $app,
        private Filesystem $files,
        private ?string $manifestPath = null,
    ) {
        invariant(
            $manifestPath is null ||
                (
                    $manifestPath !== '' &&
                    !Str\contains($manifestPath, "\0") &&
                    !Str\contains($manifestPath, '://')
                ),
            'Provider manifest cache needs a local file path',
        );
    }

    public function load(
        vec<class<ServiceProvider>> $providers,
        bool $persistent = true,
    ): void {
        $manifest = $this->loadManifest();
        if (
            $manifest is null || $this->shouldRecompile($manifest, $providers)
        ) {
            $cache = $persistent &&
                $this->manifestPath is nonnull &&
                !C\any(
                    $providers,
                    $provider ==> $this->app->getProvider($provider) is nonnull,
                );
            $cached = $cache ? $this->readManifest($providers) : null;
            $manifest = $cached ?? $this->compileManifest($providers);
            if ($cached is null && $cache)
                $manifest = $this->writeManifest($manifest);
            $this->manifest = $manifest;
        }

        foreach ($manifest['when'] as list($provider, $events))
            $this->registerLoadEvents($provider, $events);
        foreach ($manifest['eager'] as $provider)
            $this->app->register($provider);
        foreach ($manifest['deferred'] as $service => $provider) {
            if ($this->app->getProvider($provider) is null)
                $this->app->addDeferredServiceName($provider, $service);
        }
    }

    public function loadManifest(): ?ProviderManifest {
        return $this->manifest;
    }

    // The manifest stored at the manifest path, if it was compiled for
    // exactly these providers.
    private function readManifest(
        vec<class<ServiceProvider>> $providers,
    ): ?ProviderManifest {
        $path = $this->manifestPath;
        if ($path is null) return null;
        \clearstatcache();
        if (!$this->files->isFile($path) || \is_link($path)) return null;
        try {
            $size = $this->files->size($path);
            if ($size > self::MAX_MANIFEST_BYTES) return null;
            $data = \json_decode(
                $this->files->get($path),
                true,
                16,
                \JSON_FB_HACK_ARRAYS,
            );
            return self::decodeManifest($data, $providers);
        } catch (\Throwable $_failure) {
            // The cache is optional; provider registration runs outside it.
            return null;
        }
    }

    public function writeManifest(
        ProviderManifest $manifest,
    ): ProviderManifest {
        $path = $this->manifestPath;
        if ($path is null || \is_dir($path) || !\is_dir(\dirname($path)))
            return $manifest;
        $deferred = dict[];
        foreach ($manifest['deferred'] as $name => $provider)
            $deferred[$name] = self::className($provider);
        $when = dict[];
        foreach ($manifest['when'] as list($provider, $events))
            $when[self::className($provider)] = $events;
        $json = \json_encode(shape(
            'version' => self::MANIFEST_VERSION,
            'providers' => Vec\map(
                $manifest['providers'],
                $class ==> self::className($class),
            ),
            'eager' =>
                Vec\map($manifest['eager'], $class ==> self::className($class)),
            'deferred' => $deferred,
            'when' => $when,
        ));
        if (!($json is string) || Str\length($json) > self::MAX_MANIFEST_BYTES)
            return $manifest;
        try {
            $this->files->replace($path, $json);
        } catch (\Throwable $_failure) {
            // A read-only or absent cache directory cannot prevent bootstrap.
        }
        return $manifest;
    }

    public function shouldRecompile(
        ?ProviderManifest $manifest,
        vec<class<ServiceProvider>> $providers,
    ): bool {
        return $manifest is null || $manifest['providers'] !== $providers;
    }

    protected function registerLoadEvents(
        class<ServiceProvider> $provider,
        vec<ProviderClassName> $events,
    ): void {
        if (!C\is_empty($events) && $this->app->getProvider($provider) is null)
            $this->app->addDeferredProviderEventNames($provider, $events);
    }

    protected function freshManifest(
        vec<class<ServiceProvider>> $providers,
    ): ProviderManifest {
        return shape(
            'providers' => $providers,
            'eager' => vec[],
            'deferred' => dict[],
            'when' => vec[],
        );
    }

    protected function compileManifest(
        vec<class<ServiceProvider>> $providers,
    ): ProviderManifest {
        $manifest = $this->freshManifest($providers);
        $seen = keyset[];
        $contract = \HH\class_to_classname(DeferrableProvider::class);
        foreach ($providers as $provider) {
            $name = \HH\class_to_classname($provider);
            if (C\contains($seen, (string)$name)) continue;
            $seen[] = (string)$name;

            if (
                $this->app->getProvider($provider) is nonnull ||
                !\is_subclass_of($name, $contract)
            ) {
                $manifest['eager'][] = $provider;
                continue;
            }

            $instance = $this->createProvider($provider);
            if (!$instance->isDeferred()) {
                $manifest['eager'][] = $provider;
                continue;
            }
            $deferrable = $instance as DeferrableProvider;
            foreach ($deferrable->provides() as $service) {
                $manifest['deferred'][self::className($service)] = $provider;
            }
            $events =
                Vec\map($instance->when(), $event ==> self::className($event));
            $manifest['when'][] = tuple($provider, $events);
        }
        return $manifest;
    }

    public function createProvider(
        class<ServiceProvider> $provider,
    ): ServiceProvider {
        return $this->app->resolveProvider($provider);
    }

    private static function decodeManifest(
        mixed $data,
        vec<class<ServiceProvider>> $providers,
    ): ?ProviderManifest {
        if (
            !($data is dict<_, _>) ||
            ($data['version'] ?? null) !== self::MANIFEST_VERSION ||
            ($data['providers'] ?? null) !==
                Vec\map($providers, $provider ==> self::className($provider))
        ) return null;

        $storedWhen = $data['when'] ?? null;
        $storedDeferred = $data['deferred'] ?? null;
        if (!($storedWhen is dict<_, _>) || !($storedDeferred is dict<_, _>))
            return null;

        $eager = vec[];
        $when = vec[];
        $deferredProviders = dict[];
        $seen = keyset[];
        $contract = self::className(DeferrableProvider::class);
        foreach ($providers as $provider) {
            $name = self::className($provider);
            if (C\contains($seen, $name)) continue;
            $seen[] = $name;

            if (!C\contains_key($storedWhen, $name)) {
                $eager[] = $provider;
                continue;
            }
            $eventNames = $storedWhen[$name];
            if (!\is_subclass_of($name, $contract) || !($eventNames is vec<_>))
                return null;
            $events = vec[];
            foreach ($eventNames as $eventName) {
                $event = self::resolveName($eventName);
                if ($event is null) return null;
                $events[] = $event;
            }
            $when[] = tuple($provider, $events);
            $deferredProviders[$name] = $provider;
        }
        if (
            C\count($storedWhen) !== C\count($deferredProviders) ||
            ($data['eager'] ?? null) !==
                Vec\map($eager, $provider ==> self::className($provider))
        ) return null;

        $deferred = dict[];
        foreach ($storedDeferred as $name => $providerName) {
            if (!($name is string) || !($providerName is string)) return null;
            $provider = $deferredProviders[$providerName] ?? null;
            $service = self::resolveName($name);
            if ($provider is null || $service is null) return null;
            $deferred[$service] = $provider;
        }
        return shape(
            'providers' => $providers,
            'eager' => $eager,
            'deferred' => $deferred,
            'when' => $when,
        );
    }

    // The name a manifest records for a provider, service or event class.
    public static function className(class<nonnull> $class): ProviderClassName {
        return (string)\HH\class_to_classname($class);
    }

    private static function resolveName(mixed $name): ?ProviderClassName {
        if (
            !($name is string) ||
            !Regex\matches(
                $name,
                re'/^[A-Za-z_][A-Za-z_0-9]*(?:\\\\[A-Za-z_][A-Za-z_0-9]*)*$/D',
            )
        ) return null;

        if (\class_exists($name) || \enum_exists($name))
            $declared = \get_declared_classes();
        else if (\interface_exists($name))
            $declared = \get_declared_interfaces();
        else return null;

        return
            $declared is vec<_> && C\contains($declared, $name) ? $name : null;
    }
}
