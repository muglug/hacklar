namespace Illuminate\Foundation;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Support\ServiceProvider;
use type Hacklar\{ProviderClassName, ProviderManifestCache};

type ProviderManifest = shape(
    'providers' => vec<class<ServiceProvider>>,
    'eager' => vec<class<ServiceProvider>>,
    'deferred' => dict<ProviderClassName, class<ServiceProvider>>,
    'when' => vec<(class<ServiceProvider>, vec<ProviderClassName>)>,
);

final class ProviderRepository {
    private ?ProviderManifest $manifest = null;
    private ?ProviderManifestCache $cache;

    public function __construct(
        private Application $app,
        ?string $manifestPath = null,
    ) {
        $this->cache = $manifestPath is null
            ? null
            : new ProviderManifestCache($manifestPath);
    }

    public function load(
        vec<class<ServiceProvider>> $providers,
        bool $persistent = true,
    ): void {
        $manifest = $this->loadManifest();
        if (
            $manifest is null || $this->shouldRecompile($manifest, $providers)
        ) {
            $cache = $persistent ? $this->cache : null;
            if (
                $cache is nonnull &&
                C\any(
                    $providers,
                    $provider ==> $this->app->getProvider($provider) is nonnull,
                )
            ) $cache = null;
            $cached = $cache?->load($providers);
            $manifest = $cached ?? $this->compileManifest($providers);
            if ($cached is null && $cache is nonnull)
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

    public function writeManifest(
        ProviderManifest $manifest,
    ): ProviderManifest {
        $this->cache?->store($manifest);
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
                $manifest['deferred'][ProviderManifestCache::className(
                    $service,
                )] = $provider;
            }
            $events = Vec\map(
                $instance->when(),
                $event ==> ProviderManifestCache::className($event),
            );
            $manifest['when'][] = tuple($provider, $events);
        }
        return $manifest;
    }

    public function createProvider(
        class<ServiceProvider> $provider,
    ): ServiceProvider {
        return $this->app->resolveProvider($provider);
    }
}
