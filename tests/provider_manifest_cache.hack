namespace Hacklar\Test;

use namespace HH\Lib\{C, OS, Str};
use type Illuminate\Contracts\Http\Kernel as HttpKernel;
use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Http\Events\RequestHandled;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Support\ServiceProvider;

final class ManifestCacheTrace {
    public int $inspected = 0;
    public vec<string> $steps = vec[];
}

abstract class PersistentProviderAlias {}
final class PersistentProviderService extends PersistentProviderAlias {}

final class PersistentDeferredProvider
    extends ServiceProvider
    implements DeferrableProvider {
    public function provides(): vec<class<nonnull>> {
        $this->app->service<ManifestCacheTrace>()->inspected++;
        return vec[
            PersistentProviderService::class,
            PersistentProviderAlias::class,
        ];
    }

    <<__Override>>
    public function when(): vec<class<nonnull>> {
        return vec[RequestHandled::class, \Stringish::class];
    }

    <<__Override>>
    public function register(): void {
        $this->app->service<ManifestCacheTrace>()->steps[] = 'deferred';
        $this->app->withServices($services ==> {
            $services->singleton<PersistentProviderService>(
                $_ ==> new PersistentProviderService(),
            );
            $services->alias<
                PersistentProviderService,
                PersistentProviderAlias,
            >();
        });
    }
}

final class PersistentFirstProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $this->app->service<ManifestCacheTrace>()->steps[] = 'first';
    }
}

final class PersistentSecondProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $this->app->service<ManifestCacheTrace>()->steps[] = 'second';
    }
}

function cached_manifest_application(
    string $root,
    ManifestCacheTrace $trace,
    vec<class<ServiceProvider>> $providers,
    string $path = 'providers.json',
): Application {
    return Application::configure($root)
        ->withProviderManifestCache($path)
        ->withProviders($providers)
        ->withServices(
            $services ==> $services->instance<ManifestCacheTrace>($trace),
        )
        ->withRouting(($router, $_services) ==> {
            $router->get(
                '/provider-cache',
                async $_request ==> new Response(200, 'ok'),
            );
        })
        ->create();
}

async function manifest_cache_reuses_declared_providers(
    string $root,
    vec<class<ServiceProvider>> $providers,
): Awaitable<void> {
    $file = $root.'/providers.json';
    $coldTrace = new ManifestCacheTrace();
    $cold = cached_manifest_application($root, $coldTrace, $providers);
    $cold->boot();
    invariant(
        $cold->getCachedServicesPath() === $file &&
            $coldTrace->inspected === 1 &&
            $coldTrace->steps === vec['first', 'second'] &&
            $cold->isDeferredService(PersistentProviderAlias::class) &&
            \is_file($file),
        'Cold bootstrap compiles and publishes the provider manifest',
    );

    $bytes = \file_get_contents($file) as string;
    $warmTrace = new ManifestCacheTrace();
    $warm = cached_manifest_application($root, $warmTrace, $providers, $file);
    $response = await $warm->service<HttpKernel>()
        ->handle(new Request('GET', '/provider-cache'));
    invariant(
        $response->body === 'ok' &&
            $warmTrace->inspected === 0 &&
            $warmTrace->steps === vec['first', 'second', 'deferred'] &&
            \spl_object_hash($warm->service<PersistentProviderAlias>()) ===
                \spl_object_hash($warm->service<PersistentProviderService>()) &&
            \file_get_contents($file) === $bytes,
        'Warm HTTP bootstrap restores typed providers and service and event indexes without probing metadata',
    );

    $warm->configureProviders(vec[PersistentFirstProvider::class]);
    $warm->registerConfiguredProviders();
    invariant(
        \file_get_contents($file) === $bytes &&
            $warmTrace->steps === vec['first', 'second', 'deferred'],
        'A later registration batch cannot replace the complete bootstrap manifest',
    );

    $changed = new ManifestCacheTrace();
    $reordered = vec[
        PersistentSecondProvider::class,
        PersistentDeferredProvider::class,
        PersistentFirstProvider::class,
    ];
    cached_manifest_application($root, $changed, $reordered)->boot();
    invariant(
        $changed->inspected === 1 &&
            $changed->steps === vec['second', 'first'] &&
            \file_get_contents($file) !== $bytes,
        'Changing the ordered configured provider list invalidates the manifest',
    );

    $registeredTrace = new ManifestCacheTrace();
    $registered =
        cached_manifest_application($root, $registeredTrace, $providers);
    $registered->register(PersistentDeferredProvider::class);
    $reorderedBytes = \file_get_contents($file);
    $registered->boot();
    invariant(
        $registeredTrace->inspected === 0 &&
            $registeredTrace->steps === vec['deferred', 'first', 'second'] &&
            \file_get_contents($file) === $reorderedBytes,
        'Already registered providers cannot persist request-local classification',
    );
}

function manifest_cache_object(mixed $value): dict<arraykey, mixed> {
    invariant($value is dict<_, _>, 'Expected a JSON object');
    return $value;
}

function manifest_cache_falls_back(
    string $root,
    vec<class<ServiceProvider>> $providers,
): void {
    $file = $root.'/providers.json';
    cached_manifest_application($root, new ManifestCacheTrace(), $providers)
        ->boot();
    $valid = \file_get_contents($file) as string;
    $data = manifest_cache_object(
        \json_decode($valid, true, 16, \JSON_FB_HACK_ARRAYS),
    );
    $corruptService = $data;
    $class = (string)\HH\class_to_classname(PersistentDeferredProvider::class);
    $corruptService['deferred'] = dict['Missing\\Service' => $class];
    $corruptEvent = $data;
    $corruptEvent['when'] = dict[$class => vec['Missing\\Event']];
    $unknownProvider = $data;
    $unknownProvider['deferred'] = dict[
        (string)\HH\class_to_classname(PersistentProviderAlias::class) =>
            (string)\HH\class_to_classname(PersistentFirstProvider::class),
    ];
    $nonCanonical = $data;
    $nonCanonical['when'] = dict[
        $class => vec[Str\lowercase(
            (string)\HH\class_to_classname(RequestHandled::class),
        )],
    ];
    $version = $data;
    $version['version'] = 0;
    $invalidManifests = vec[
        '<?php throw new RuntimeException("must stay inert");',
        \json_encode($corruptService) as string,
        \json_encode($corruptEvent) as string,
        \json_encode($unknownProvider) as string,
        \json_encode($version) as string,
        \json_encode($nonCanonical) as string,
        Str\repeat('x', 1048577),
    ];
    foreach ($invalidManifests as $invalid) {
        \file_put_contents($file, $invalid);
        $trace = new ManifestCacheTrace();
        $recovered = cached_manifest_application($root, $trace, $providers);
        $recovered->boot();
        invariant(
            $trace->inspected === 1 &&
                $trace->steps === vec['first', 'second'] &&
                $recovered->isDeferredService(PersistentProviderAlias::class) &&
                \file_get_contents($file) === $valid,
            'An invalid on-disk manifest is rebuilt before applying registrations',
        );
    }

    $trace = new ManifestCacheTrace();
    $noDirectory = cached_manifest_application(
        $root,
        $trace,
        $providers,
        'missing/providers.json',
    );
    $noDirectory->boot();
    invariant(
        $trace->inspected === 1 && $trace->steps === vec['first', 'second'],
        'An unavailable cache directory does not prevent bootstrap',
    );
    $files = \scandir($root);
    invariant(
        $files is vec<_> && C\count($files) === 3,
        'Publishing a manifest leaves no temporary files behind',
    );
}

async function manifest_cache_explicit_event_registration(
    string $root,
): Awaitable<void> {
    $trace = new ManifestCacheTrace();
    $app = cached_manifest_application($root, $trace, vec[]);
    $app->addDeferredProviderEvents(
        PersistentDeferredProvider::class,
        vec[RequestHandled::class],
    );
    $response = await $app->service<HttpKernel>()
        ->handle(new Request('GET', '/provider-cache'));
    invariant(
        $response->body === 'ok' && $trace->steps === vec['deferred'],
        'Explicit typed event registration still uses normal dispatch',
    );
}

<<__EntryPoint>>
async function provider_manifest_cache_tests(): Awaitable<void> {
    $root = OS\mkdtemp(\sys_get_temp_dir().'/provider-cache-XXXXXX');
    $providers = vec[
        PersistentFirstProvider::class,
        PersistentDeferredProvider::class,
        PersistentSecondProvider::class,
    ];
    try {
        await manifest_cache_reuses_declared_providers($root, $providers);
        manifest_cache_falls_back($root, $providers);
        await manifest_cache_explicit_event_registration($root);
    } finally {
        $file = $root.'/providers.json';
        if (\is_file($file)) \unlink($file);
        \rmdir($root);
    }
    echo "Durable provider manifests passed\n";
}
