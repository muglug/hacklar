namespace Hacklar\Test;

use type Illuminate\Container\Container;
use type Illuminate\Contracts\Console\Kernel as ConsoleKernel;
use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Encryption\EncryptionServiceProvider;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Router;
use type Illuminate\Support\ServiceProvider;
use type Hacklar\Packages;

final class ProviderManifestProbe {
    public vec<string> $phases = vec[];
    public int $inspections = 0;
    public bool $fail = false;
}

final class PackageManifestService {}

abstract class ManifestServiceAlias {}

final class ManifestDeferredService extends ManifestServiceAlias {}

final class ManifestDeferredProvider
    extends ServiceProvider
    implements DeferrableProvider {
    public function provides(): vec<class<nonnull>> {
        $this->app->service<ProviderManifestProbe>()->inspections++;
        return vec[ManifestDeferredService::class, ManifestServiceAlias::class];
    }

    <<__Override>>
    public function register(): void {
        $this->app->service<ProviderManifestProbe>()->phases[] =
            'deferred register';
        $this->app->withServices($services ==> {
            $services->singleton<ManifestDeferredService>(
                $_ ==> new ManifestDeferredService(),
            );
            $services->alias<ManifestDeferredService, ManifestServiceAlias>();
        });
    }

    <<__Override>>
    public function boot(): void {
        $this->app->service<ProviderManifestProbe>()->phases[] =
            'deferred boot';
    }
}

final class DiscoveredManifestProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        invariant(
            $this->app->getProvider(EncryptionServiceProvider::class)
                is nonnull,
            'Framework providers register before discovered packages',
        );
        $this->app->service<ProviderManifestProbe>()->phases[] =
            'package register';
        $this->app->withServices($services ==> {
            $services->singleton<PackageManifestService>(
                $_ ==> new PackageManifestService(),
            );
        });
    }

    <<__Override>>
    public function boot(): void {
        $this->app->service<ProviderManifestProbe>()->phases[] = 'package boot';
    }
}

final class AppManifestProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $probe = $this->app->service<ProviderManifestProbe>();
        if ($probe->fail) throw new \RuntimeException('Eager bootstrap failed');
        invariant(
            $this->app->getProvider(DiscoveredManifestProvider::class)
                is nonnull,
            'Discovered packages register before application providers',
        );
        $probe->phases[] = 'app register';
    }

    <<__Override>>
    public function boot(): void {
        $this->app->service<ProviderManifestProbe>()->phases[] = 'app boot';
    }
}

final class IgnoredManifestProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        invariant_violation('An excluded provider must stay unregistered');
    }
}

function manifest_packages(): Packages {
    $packages = new Packages();
    $packages->add('vendor/discovery', shape(
        'providers' => vec[
            DiscoveredManifestProvider::class,
            ManifestDeferredProvider::class,
        ],
        'dont_discover' => vec['vendor/package-ignored'],
        'routes' => (Router $router, Container $services) ==> {
            $services->get<PackageManifestService>();
            $router->get(
                '/package',
                async $_request ==> new Response(200, 'package'),
            );
            $router->get('/deferred', async $_request ==> {
                $service = $services->get<ManifestServiceAlias>();
                invariant(
                    $service is ManifestDeferredService,
                    'Expected the advertised service',
                );
                return new Response(200, 'deferred');
            });
        },
    ));
    $packages->add(
        'vendor/root-ignored',
        shape('providers' => vec[IgnoredManifestProvider::class]),
    );
    $packages->add(
        'vendor/package-ignored',
        shape('providers' => vec[IgnoredManifestProvider::class]),
    );
    return $packages;
}

function manifest_application(ProviderManifestProbe $probe): Application {
    return Application::configure()->withServices(
        $services ==> $services->instance<ProviderManifestProbe>($probe),
    )
        ->withProviders(vec[
            AppManifestProvider::class,
            EncryptionServiceProvider::class,
        ])
        ->create();
}

async function discover_provider_manifest_http(): Awaitable<void> {
    $probe = new ProviderManifestProbe();
    $packages = manifest_packages();
    $app = manifest_application($probe);
    $packages->web($app, keyset['vendor/root-ignored']);
    invariant(
        $packages->providerManifest(keyset['*'])->providers() === vec[] &&
            $probe->phases === vec[] &&
            $probe->inspections === 0,
        'Disabling discovery yields no providers and package setup waits for bootstrap',
    );

    $response = await $app->handle(new Request('GET', '/package'));
    invariant(
        $response->status === 200 &&
            $response->body === 'package' &&
            $app->isDeferredService(ManifestServiceAlias::class) &&
            $app->getDeferredServices() ===
                dict[
                    (string)\HH\class_to_classname(
                        ManifestDeferredService::class,
                    ) => ManifestDeferredProvider::class,
                    (string)\HH\class_to_classname(
                        ManifestServiceAlias::class,
                    ) => ManifestDeferredProvider::class,
                ] &&
            $app->getProvider(ManifestDeferredProvider::class) is null &&
            $probe->inspections === 1 &&
            $probe->phases ===
                vec[
                    'package register',
                    'app register',
                    'package boot',
                    'app boot',
                ],
        'HTTP bootstrap orders eager providers before routes and advertises the deferred aliases',
    );

    $deferred = await $app->handle(new Request('GET', '/deferred'));
    $service = $app->service<ManifestDeferredService>();
    invariant(
        $deferred->status === 200 &&
            $deferred->body === 'deferred' &&
            !$app->isDeferredService(ManifestServiceAlias::class) &&
            !$app->isDeferredService(ManifestDeferredService::class) &&
            \spl_object_hash($service) ===
                \spl_object_hash($app->service<ManifestServiceAlias>()) &&
            $probe->phases ===
                vec[
                    'package register',
                    'app register',
                    'package boot',
                    'app boot',
                    'deferred register',
                    'deferred boot',
                ],
        'A request activates one deferred provider for both service keys',
    );
}

async function retry_provider_manifest_in_console(): Awaitable<void> {
    $probe = new ProviderManifestProbe();
    $probe->fail = true;
    $packages = manifest_packages();
    $app = Application::configure()
        ->withServices(
            $services ==> $services->instance<ProviderManifestProbe>($probe),
        )
        ->withProviders(
            vec[AppManifestProvider::class, EncryptionServiceProvider::class],
        )
        ->withPackageManifest(
            $packages->providerManifest(keyset['vendor/root-ignored']),
        )
        ->withCommands(($console, $services) ==> {
            $console->command('probe:providers', 0, 0, async $_args ==> {
                invariant(
                    $services->get<ManifestServiceAlias>()
                        is ManifestDeferredService,
                    'A console command can activate a provider discovered during startup',
                );
            });
        })
        ->create();
    $kernel = $app->service<ConsoleKernel>();

    try {
        await $kernel->handle(vec['probe:providers']);
        invariant_violation('Expected an eager provider failure');
    } catch (\RuntimeException $error) {
        invariant(
            $error->getMessage() === 'Eager bootstrap failed' &&
                $probe->phases === vec['package register'] &&
                $probe->inspections === 1 &&
                !$app->isDeferredService(ManifestServiceAlias::class),
            'A failed eager registration leaves the deferred manifest unapplied',
        );
    }
    $probe->fail = false;
    $status = await $kernel->handle(vec['probe:providers']);
    invariant(
        $status === 0 &&
            $probe->inspections === 1 &&
            $probe->phases ===
                vec[
                    'package register',
                    'app register',
                    'package boot',
                    'app boot',
                    'deferred register',
                    'deferred boot',
                ],
        'Console bootstrap retries and reuses the matching manifest without duplicate lifecycle calls',
    );
}

<<__EntryPoint>>
async function provider_manifest_tests(): Awaitable<void> {
    await discover_provider_manifest_http();
    await retry_provider_manifest_in_console();
    echo "Provider manifest bootstrap passed\n";
}
