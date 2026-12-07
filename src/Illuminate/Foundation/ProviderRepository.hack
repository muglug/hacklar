namespace Illuminate\Foundation;

use namespace HH\Lib\C;
use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Support\ServiceProvider;

type ProviderManifest = shape(
    'providers' => vec<class<ServiceProvider>>,
    'eager' => vec<class<ServiceProvider>>,
    'deferred' => dict<string, (class<nonnull>, class<ServiceProvider>)>,
    'when' => vec<(class<ServiceProvider>, vec<class<nonnull>>)>,
);

final class ProviderRepository {
    private ?ProviderManifest $manifest = null;

    public function __construct(private Application $app) {}

    public function load(vec<class<ServiceProvider>> $providers): void {
        $manifest = $this->loadManifest();
        if (
            $manifest is null || $this->shouldRecompile($manifest, $providers)
        ) {
            $manifest = $this->compileManifest($providers);
            $this->manifest = $manifest;
        }

        foreach ($manifest['when'] as list($provider, $events))
            $this->registerLoadEvents($provider, $events);
        foreach ($manifest['eager'] as $provider)
            $this->app->register($provider);
        foreach ($manifest['deferred'] as list($service, $provider)) {
            if ($this->app->getProvider($provider) is null)
                $this->app->addDeferredServices($provider, vec[$service]);
        }
    }

    public function loadManifest(): ?ProviderManifest {
        return $this->manifest;
    }

    public function shouldRecompile(
        ?ProviderManifest $manifest,
        vec<class<ServiceProvider>> $providers,
    ): bool {
        return $manifest is null || $manifest['providers'] !== $providers;
    }

    protected function registerLoadEvents(
        class<ServiceProvider> $provider,
        vec<class<nonnull>> $events,
    ): void {
        if (!C\is_empty($events) && $this->app->getProvider($provider) is null)
            $this->app->addDeferredProviderEvents($provider, $events);
    }

    private function compileManifest(
        vec<class<ServiceProvider>> $providers,
    ): ProviderManifest {
        $eager = vec[];
        $deferred = dict[];
        $when = vec[];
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
                $eager[] = $provider;
                continue;
            }

            $instance = $this->createProvider($provider);
            if (!$instance->isDeferred()) {
                $eager[] = $provider;
                continue;
            }
            $deferrable = $instance as DeferrableProvider;
            foreach ($deferrable->provides() as $service) {
                $key = (string)\HH\class_to_classname($service);
                $deferred[$key] = tuple($service, $provider);
            }
            $when[] = tuple($provider, $instance->when());
        }
        return shape(
            'providers' => $providers,
            'eager' => $eager,
            'deferred' => $deferred,
            'when' => $when,
        );
    }

    public function createProvider(
        class<ServiceProvider> $provider,
    ): ServiceProvider {
        return $this->app->resolveProvider($provider);
    }
}
