namespace Hacklar\Test;

use namespace HH\Lib\{C, Str, Vec};

use type Illuminate\Container\Container;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Bootstrap\{BootProviders, RegisterProviders};
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\{RouteFileLoader, Router, UrlGenerator};
use type Illuminate\Support\ServiceProvider;
use type Hacklar\{Method, Packages};
use type HackCompat\{Handler, Middleware};

final class BootstrapSteps {
    public vec<string> $events = vec[];
    public int $attempts = 0;
}

final class ProbeBootstrapper extends \Hacklar\Bootstrapper {
    <<__Override>>
    public function bootstrap(Application $app): void {
        invariant(
            $app->hasBeenBootstrapped(),
            'Bootstrap marks the application before running a stage',
        );
        $app->service<BootstrapSteps>()->events[] = 'probe';
    }
}

final class BootstrapTestProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $this->app->service<BootstrapSteps>()->events[] = 'register';
        $this->app->boot();
    }

    <<__Override>>
    public function boot(): void {
        $this->app->service<BootstrapSteps>()->events[] = 'boot';
    }
}

final class MergedBootstrapProvider extends ServiceProvider {}

final class PublishingProvider extends ServiceProvider {
    <<__Override>>
    public function boot(): void {
        $this->publishes(
            dict['/pkg/config.php' => '/app/config/pkg.php'],
            vec[
                'pkg-config',
            ],
        );
        $this->publishesMigrations(
            dict['/pkg/migrations' => '/app/database/migrations'],
            vec['pkg-migrations'],
        );
        $this->callAfterResolving<BootstrapSteps>(($steps, $_container) ==> {
            $steps->events[] = 'after resolving';
        });
    }
}

final class VendorAssetsProvider extends ServiceProvider {
    public static string $root = '';

    <<__Override>>
    public function boot(): void {
        $root = self::$root;
        $this->publishes(
            dict[$root.'/pkg/config.php' => $root.'/app/config/pkg.php'],
            vec['vendor-config'],
        );
        $this->publishes(
            dict[$root.'/pkg/views' => $root.'/app/views/pkg'],
            vec['vendor-views'],
        );
        $this->publishesMigrations(
            dict[
                $root.'/pkg/2020_01_01_000000_create_things.php' =>
                    $root.'/app/migrations/2020_01_01_000000_create_things.php',
            ],
            vec['vendor-migrations'],
        );
    }
}

final class RetryBootstrapProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $steps = $this->app->service<BootstrapSteps>();
        $steps->attempts++;
        if ($steps->attempts === 1)
            throw new \DomainException('Temporary registration failure');
        $steps->events[] = 'retry register';
    }

    <<__Override>>
    public function boot(): void {
        $this->app->service<BootstrapSteps>()->events[] = 'retry boot';
    }
}

function foundation_route_file(string $name, string $uri): RouteFileLoader {
    return (Router $router, Container $services) ==> {
        $services->get<BootstrapSteps>()->events[] = $name;
        $router->named(
            Method::GET,
            $name,
            $uri,
            async $_ ==> new Response($name, 200),
        );
    };
}

function foundation_route_group_header(string $label): Middleware {
    return async (Request $request, Handler $next) ==> {
        $response = await $next($request);
        $response->headers['X-Route-Group'] = $label;
        return $response;
    };
}

async function foundation_route_files_contract(): Awaitable<void> {
    $steps = new BootstrapSteps();
    $app = Application::configure()
        ->withServices($services ==> {
            $services->instance<BootstrapSteps>($steps);
            $services->instance<UrlGenerator>(
                new UrlGenerator('https://example.test', 'test-signing-key'),
            );
        })
        ->withProviders(vec[BootstrapTestProvider::class])
        ->withRouting(
            foundation_route_file('inline', '/inline'),
            shape(
                'api' => vec[
                    foundation_route_file('api.first', '/first'),
                    foundation_route_file('api.second', '/second'),
                ],
                'api_prefix' => '/v3/api/',
                'health' => '/health',
                'web' => foundation_route_file('web', '/index'),
                'then' => foundation_route_file('then', '/tail'),
            ),
        )
        ->withMiddlewareConfiguration($middleware ==> {
            $middleware->group(
                'api',
                vec[foundation_route_group_header('api')],
            );
        })
        ->create();

    $packages = new Packages();
    $packages->add('fixture/routes', shape(
        'routes' => foundation_route_file('package', '/vendor/routes'),
    ));
    $packages->web($app);
    $app->booted($application ==> {
        invariant(
            $application->isBooted(),
            'The booted callback observes a booted app',
        );
        $steps->events[] = 'booted';
    });
    invariant(
        !$app->isBooted() && $steps->events === vec['inline', 'package'],
        'Inline and package registration stay eager while route files wait for boot',
    );

    $url = $app->route('api.second', dict['page' => '2']);
    invariant(
        $url === 'https://example.test/v3/api/second?page=2',
        'Unsigned named URL generation bootstraps the pending route files',
    );
    $signed = $app->signedRoute('api.second', dict[], 2000000000);
    invariant(
        Str\starts_with(
            $signed,
            'https://example.test/v3/api/second?expires=2000000000&signature=',
        ),
        'Signed URLs can resolve named file routes before a request',
    );
    $order = vec[
        'inline',
        'package',
        'register',
        'boot',
        'api.first',
        'api.second',
        'web',
        'then',
        'booted',
    ];
    invariant(
        $steps->events === $order &&
            Vec\map($app->routes(), $route ==> $route->uri()) ===
                vec[
                    '/inline',
                    '/vendor/routes',
                    '/v3/api/first',
                    '/v3/api/second',
                    '/health',
                    '/index',
                    '/tail',
                ],
        'File routes follow provider boot and precede booted callbacks in list order',
    );

    $app->configureMiddleware($middleware ==> {
        $middleware->group('web', vec[foundation_route_group_header('web')]);
    });
    foreach (
        vec[
            tuple('/v3/api/first', 'api.first', 'api'),
            tuple('/v3/api/second', 'api.second', 'api'),
            tuple('/index', 'web', 'web'),
            tuple('/tail', 'then', null),
            tuple('/inline', 'inline', null),
            tuple('/vendor/routes', 'package', null),
        ] as list($path, $name, $group)
    ) {
        $reply = await $app->handle(new Request('GET', $path));
        invariant(
            $reply->status === 200 &&
                $reply->body === $name &&
                ($reply->headers['X-Route-Group'] ?? null) === $group,
            'The expected route file and middleware group handle %s',
            $path,
        );
    }
    invariant(
        $steps->events === $order,
        'Handling does not replay the route loaders',
    );

    $other = Application::configure()
        ->withMaintenance(() ==> new Response('maintenance', 503))
        ->withRouting(null, shape('health' => '/other-probe'))
        ->create();
    $blocked = await $other->handle(new Request('GET', '/health'));
    invariant(
        $blocked->status === 503,
        'A health path exemption is local to the application that configured it',
    );
}

async function foundation_route_file_recovery_contract(): Awaitable<void> {
    $steps = new BootstrapSteps();
    $app = Application::configure()
        ->withServices(
            $services ==> $services->instance<BootstrapSteps>($steps),
        )
        ->withProviders(vec[BootstrapTestProvider::class])
        ->withRouting(null, shape(
            'api' => foundation_route_file('api.stable', '/stable'),
            'web' => (Router $routes, Container $services) ==> {
                $state = $services->get<BootstrapSteps>();
                $state->attempts++;
                if ($state->attempts === 1) {
                    $routes->get(
                        '/partial',
                        async $_ ==> new Response('partial', 200),
                    );
                    $routes->get(
                        '/api/stable',
                        async $_ ==> new Response('overwritten', 200),
                    );
                    throw new \DomainException('Temporary route file failure');
                }
                foundation_route_file('recovered', '/recovered')(
                    $routes,
                    $services,
                );
            },
        ))
        ->create();
    $failed = await $app->handle(new Request('GET', '/recovered'));
    invariant(
        $failed->status === 500 &&
            !$app->isBooted() &&
            $steps->events === vec['register', 'boot', 'api.stable'],
        'A route file failure reaches the normal bootstrap error handler',
    );
    invariant(
        Vec\map($app->routes(), $route ==> $route->uri()) ===
            vec['/api/stable', '/recovered'] &&
            $steps->attempts === 2 &&
            $steps->events ===
                vec['register', 'boot', 'api.stable', 'recovered'],
        'Early listing retries only the failed file and drops its partial route changes',
    );
    $stable = await $app->handle(new Request('GET', '/api/stable'));
    $partial = await $app->handle(new Request('GET', '/partial'));
    invariant(
        $stable->body === 'api.stable' && $partial->status === 404,
        'The failed file rolls back both added and overwritten routes',
    );

    $attempts = new \HH\Lib\Ref(0);
    try {
        $app->withRouteFiles(vec[
            foundation_route_file('late.stable', '/late-stable'),
            (Router $routes, Container $services) ==> {
                $attempts->value++;
                if ($attempts->value === 1) {
                    $app->withRouteFiles(vec[
                        foundation_route_file(
                            'late.discarded',
                            '/late-discarded',
                        ),
                    ]);
                    throw new \DomainException(
                        'Temporary late route file failure',
                    );
                }
                foundation_route_file('late.recovered', '/late-recovered')(
                    $routes,
                    $services,
                );
            },
        ]);
        invariant_violation('Expected the late route registration failure');
    } catch (\DomainException $error) {
        invariant(
            $error->getMessage() === 'Temporary late route file failure',
            'The late file preserves its failure',
        );
    }
    $recovered = await $app->handle(new Request('GET', '/late-recovered'));
    $discarded = await $app->handle(new Request('GET', '/late-discarded'));
    invariant(
        $recovered->body === 'late.recovered' &&
            $discarded->status === 404 &&
            $steps->events ===
                vec[
                    'register',
                    'boot',
                    'api.stable',
                    'recovered',
                    'late.stable',
                    'late.recovered',
                ],
        'A request retries late files without replaying successful files or keeping a failed loader’s additions',
    );
}

function application_container_forwarding(): void {
    $app = new Application();
    $steps = new BootstrapSteps();
    invariant(!$app->bound<BootstrapSteps>(), 'Nothing is bound yet');
    $app->instance<BootstrapSteps>($steps);
    $app->tag<BootstrapSteps>('steps');
    invariant(
        $app->bound<BootstrapSteps>() &&
            $app->has<BootstrapSteps>() &&
            $app->make<BootstrapSteps>() === $steps &&
            $app->get<BootstrapSteps>() === $steps &&
            $app->container()->get<BootstrapSteps>() === $steps &&
            vec($app->tagged('steps')) === vec[$steps] &&
            $app->factory<BootstrapSteps>()() === $steps,
        'The application forwards container calls to its container',
    );

    $app->setBasePath('/srv/app/')->setLocale('en');
    $sep = \DIRECTORY_SEPARATOR;
    invariant(
        $app->path('Models') === '/srv/app'.$sep.'app'.$sep.'Models' &&
            $app->configPath('app.php') ===
                '/srv/app'.$sep.'config'.$sep.'app.php' &&
            $app->databasePath('seeders') ===
                '/srv/app'.$sep.'database'.$sep.'seeders' &&
            $app->langPath('en') === '/srv/app'.$sep.'lang'.$sep.'en' &&
            $app->publicPath('index.php') ===
                '/srv/app'.$sep.'public'.$sep.'index.php' &&
            $app->resourcePath() === '/srv/app'.$sep.'resources' &&
            $app->viewPath('home') ===
                '/srv/app'.$sep.'resources'.$sep.'views'.$sep.'home' &&
            $app->bootstrapPath('cache') ===
                '/srv/app'.$sep.'bootstrap'.$sep.'cache' &&
            $app->environmentFilePath() === '/srv/app'.$sep.'.env' &&
            $app->joinPaths('/a', '') === '/a',
        'Application paths default under the base path',
    );
    $moved = $app->useAppPath('/code')
        ->useBootstrapPath('/boot')
        ->useConfigPath('/conf')
        ->useDatabasePath('/db')
        ->useLangPath('/lang')
        ->usePublicPath('/www')
        ->useStoragePath('/var')
        ->loadEnvironmentFrom('.env.testing')
        ->useEnvironmentPath('/env');
    invariant(
        $moved->path() === '/code' &&
            $app->bootstrapPath() === '/boot' &&
            $app->configPath() === '/conf' &&
            $app->databasePath() === '/db' &&
            $app->langPath() === '/lang' &&
            $app->publicPath() === '/www' &&
            $app->storagePath('logs') === '/var'.$sep.'logs' &&
            $app->environmentFile() === '.env.testing' &&
            $app->environmentFilePath() === '/env'.$sep.'.env.testing' &&
            $app->version() === Application::VERSION,
        'Application paths can be moved',
    );

    $environment = $app->detectEnvironment(() ==> 'staging-eu');
    invariant(
        $environment === 'staging-eu' &&
            $app->environment() === 'staging-eu' &&
            $app->currentEnvironmentIs('local', 'staging-*') &&
            !$app->currentEnvironmentIs('production') &&
            !$app->isLocal() &&
            !$app->isProduction() &&
            !$app->runningUnitTests(),
        'The environment can be detected and matched',
    );
    $app->detectEnvironment(() ==> 'testing');
    invariant(
        $app->runningUnitTests() && $app->runningInConsole(),
        'Tests run in the console',
    );

    $boot = '/boot'.$sep;
    \putenv('APP_ROUTES_CACHE=custom/routes.php');
    \putenv('APP_EVENTS_CACHE=/var/cache/events.php');
    \putenv('APP_DEBUG=true');
    $routesPath = $app->getCachedRoutesPath();
    $eventsPath = $app->getCachedEventsPath();
    $debug = $app->hasDebugModeEnabled();
    \putenv('APP_ROUTES_CACHE');
    \putenv('APP_EVENTS_CACHE');
    \putenv('APP_DEBUG');
    \putenv('APP_PACKAGES_CACHE=~/packages.php');
    $prefixed = $app->addAbsoluteCachePathPrefix('~')->getCachedPackagesPath();
    \putenv('APP_PACKAGES_CACHE');
    invariant(
        $app->getCachedConfigPath() === $boot.'cache'.$sep.'config.php' &&
            $app->getCachedPackagesPath() ===
                $boot.'cache'.$sep.'packages.php' &&
            $app->getBootstrapProvidersPath() === $boot.'providers.php' &&
            $routesPath === '/srv/app'.$sep.'custom/routes.php' &&
            $eventsPath === '/var/cache/events.php' &&
            $prefixed === '~/packages.php' &&
            $debug &&
            !$app->hasDebugModeEnabled() &&
            !$app->configurationIsCached() &&
            !$app->routesAreCached() &&
            !$app->eventsAreCached() &&
            !$app->runningConsoleCommand('definitely-not-running'),
        'Cache paths default under bootstrap/cache and honor overrides',
    );
    try {
        $app->abort(403, 'Nope', dict['X-Reason' => 'test']);
    } catch (\Hacklar\HttpError $error) {
        invariant(
            $error->status === 403 &&
                $error->getMessage() === 'Nope' &&
                $error->headers === dict['X-Reason' => 'test'],
            'abort throws an HTTP error',
        );
    }
    $root = \sys_get_temp_dir().'/app-namespace-'.\bin2hex(\random_bytes(4));
    \mkdir($root.'/src', 0700, true);
    \file_put_contents(
        $root.'/composer.json',
        '{"autoload":{"psr-4":{"Acme\\\\":"src/"}}}',
    );
    $located = (new Application())->setBasePath($root)
        ->useAppPath($root.'/src');
    $namespace = $located->getNamespace();
    \unlink($root.'/composer.json');
    \rmdir($root.'/src');
    \rmdir($root);
    invariant(
        $namespace === 'Acme\\' && $located->getNamespace() === 'Acme\\',
        'The application namespace comes from composer.json',
    );

    $app->setLocale('fr');
    $app->setFallbackLocale('de');
    invariant(
        $app->getLocale() === 'fr' &&
            $app->currentLocale() === 'fr' &&
            $app->isLocale('fr') &&
            $app->getFallbackLocale() === 'de',
        'Application locale',
    );
    $publishing = new PublishingProvider($app);
    $publishing->boot();
    $all = ServiceProvider::pathsToPublish();
    invariant(
        $publishing->provides() === vec[] &&
            $steps->events === vec['after resolving'] &&
            ServiceProvider::pathsToPublish(nameof PublishingProvider) ===
                $all &&
            C\count($all) === 2 &&
            ServiceProvider::pathsToPublish(null, 'pkg-config') ===
                dict['/pkg/config.php' => '/app/config/pkg.php'] &&
            ServiceProvider::pathsToPublish(
                nameof PublishingProvider,
                'pkg-migrations',
            ) ===
                dict['/pkg/migrations' => '/app/database/migrations'] &&
            ServiceProvider::pathsToPublish(
                nameof PublishingProvider,
                'none',
            ) ===
                dict[] &&
            ServiceProvider::pathsToPublish('Missing') === dict[] &&
            ServiceProvider::publishableProviders() ===
                vec[nameof PublishingProvider] &&
            ServiceProvider::publishableGroups() ===
                vec['pkg-config', 'pkg-migrations'] &&
            ServiceProvider::publishableMigrationPaths() ===
                vec['/pkg/migrations'],
        'Providers record publishable paths by provider and tag',
    );
    invariant(
        $app->getLoadedProviders() === dict[] &&
            !$app->providerIsLoaded(nameof BootstrapTestProvider),
        'No providers are loaded yet',
    );
}

async function vendor_publish_command(): Awaitable<void> {
    $root = \sys_get_temp_dir().'/vendor-publish-'.\bin2hex(\random_bytes(4));
    \mkdir($root.'/pkg/views/partials', 0700, true);
    \file_put_contents($root.'/pkg/config.php', 'new config');
    \file_put_contents($root.'/pkg/views/index.xhp', 'index');
    \file_put_contents($root.'/pkg/views/partials/row.xhp', 'row');
    \file_put_contents($root.'/pkg/2020_01_01_000000_create_things.php', 'up');
    VendorAssetsProvider::$root = $root;
    $app = Application::configure()
        ->withProviders(vec[VendorAssetsProvider::class])
        ->create();
    $app->setBasePath($root);
    $kernel = $app->make<\Illuminate\Foundation\Console\Kernel>();
    $usage = await $kernel->call('vendor:publish');
    $config = await $kernel->call('vendor:publish', vec['--tag=vendor-config']);
    \file_put_contents($root.'/app/config/pkg.php', 'edited');
    await $kernel->call('vendor:publish', vec['--tag=vendor-config']);
    $kept = \file_get_contents($root.'/app/config/pkg.php');
    await $kernel->call(
        'vendor:publish',
        vec['--tag=vendor-config', '--force'],
    );
    $forced = \file_get_contents($root.'/app/config/pkg.php');
    $views = await $kernel->call(
        'vendor:publish',
        vec['--tag=vendor-views,missing-tag'],
    );
    $viewsOutput = $kernel->output();
    await $kernel->call('vendor:publish', vec['--tag=vendor-migrations']);
    $migrations = \scandir($root.'/app/migrations');
    invariant($migrations is vec<_>, 'Migrations were published');
    $migrated = \HH\Lib\Vec\filter(
        \HH\Lib\Vec\map($migrations, $name ==> (string)$name),
        $name ==> Str\ends_with($name, '_create_things.php'),
    );
    invariant(
        $usage === 2 &&
            $config === 0 &&
            $kept === 'edited' &&
            $forced === 'new config' &&
            $views === 0 &&
            \file_get_contents($root.'/app/views/pkg/index.xhp') === 'index' &&
            \file_get_contents($root.'/app/views/pkg/partials/row.xhp') ===
                'row' &&
            Str\contains($viewsOutput, 'Copying directory') &&
            Str\contains(
                $viewsOutput,
                'No publishable resources for tag [missing-tag].',
            ) &&
            \HH\Lib\C\count($migrated) === 1 &&
            !Str\starts_with($migrated[0] ?? '', '2020_01_01_000000'),
        'vendor:publish copies tagged files, directories and dated migrations',
    );
    \Illuminate\Foundation\Console\VendorPublishCommand::dontUpdateMigrationDates();
    await $kernel->call('vendor:publish', vec['--tag=vendor-migrations']);
    invariant(
        \file_exists(
            $root.'/app/migrations/2020_01_01_000000_create_things.php',
        ),
        'Migration dates can be kept',
    );
    remove_tree($root);
}

function remove_tree(string $path): void {
    if (!\is_dir($path)) {
        \unlink($path);
        return;
    }
    $entries = \scandir($path);
    invariant($entries is vec<_>, 'Cannot list %s', $path);
    foreach ($entries as $entry) {
        $name = (string)$entry;
        if ($name !== '.' && $name !== '..') remove_tree($path.'/'.$name);
    }
    \rmdir($path);
}

<<__EntryPoint>>
async function foundation_bootstrap_tests(): Awaitable<void> {
    application_container_forwarding();
    await vendor_publish_command();
    $steps = new BootstrapSteps();
    $app = Application::configure()
        ->withServices(
            $services ==> $services->instance<BootstrapSteps>($steps),
        )
        ->withProviders(vec[BootstrapTestProvider::class])
        ->withProviders(vec[BootstrapTestProvider::class])
        ->withRouting(($routes, $_services) ==> {
            $routes->get(
                '/bootstrapped',
                async $_ ==> new Response('ready', 200),
            );
        })
        ->create();
    invariant(
        !$app->hasBeenBootstrapped() && !$app->isBooted(),
        'Building the application leaves bootstrap work pending',
    );
    $app->beforeBootstrapping(ProbeBootstrapper::class, $application ==> {
        $application->service<BootstrapSteps>()->events[] = 'before probe';
    });
    $app->afterBootstrapping(ProbeBootstrapper::class, $application ==> {
        $application->service<BootstrapSteps>()->events[] = 'after probe';
    });
    $app->bootstrapWith(vec[ProbeBootstrapper::class]);
    invariant(
        $app->hasBeenBootstrapped() &&
            !$app->isBooted() &&
            $steps->events === vec['before probe', 'probe', 'after probe'],
        'An explicit stage runs its before and after callbacks in order',
    );
    $app->beforeBootstrapping(RegisterProviders::class, $application ==> {
        invariant(
            $application->getProvider(BootstrapTestProvider::class) is null,
            'Provider is pending at the start of registration',
        );
        $steps->events[] = 'before register';
    });
    $app->afterBootstrapping(RegisterProviders::class, $application ==> {
        invariant(
            $application->getProvider(BootstrapTestProvider::class)
                is nonnull &&
                !$application->isBooted(),
            'The registration stage publishes providers before booting',
        );
        $steps->events[] = 'after register';
    });
    $app->beforeBootstrapping(BootProviders::class, $_application ==> {
        $steps->events[] = 'before boot';
    });
    $app->afterBootstrapping(BootProviders::class, $application ==> {
        invariant(
            $application->isBooted(),
            'The application is booted when the final stage completes',
        );
        $steps->events[] = 'after boot';
    });
    RegisterProviders::merge(vec[MergedBootstrapProvider::class]);
    RegisterProviders::merge(vec[MergedBootstrapProvider::class]);
    $first = await $app->handle(new Request('GET', '/bootstrapped'));
    $second = await $app->handle(new Request('GET', '/bootstrapped'));
    $merged = $app->getProviders(MergedBootstrapProvider::class);
    RegisterProviders::flushState();
    invariant(
        \HH\Lib\C\count($merged) === 1,
        'Merged providers register once after the configured ones',
    );
    invariant(
        $first->body === 'ready' &&
            $second->body === 'ready' &&
            $steps->events ===
                vec[
                    'before probe',
                    'probe',
                    'after probe',
                    'before register',
                    'register',
                    'after register',
                    'before boot',
                    'boot',
                    'after boot',
                ],
        'The HTTP path registers and boots configured providers once after any explicit stages',
    );

    $retrySteps = new BootstrapSteps();
    $retryApp = Application::configure()
        ->withServices(
            $services ==> $services->instance<BootstrapSteps>($retrySteps),
        )
        ->withProviders(
            vec[BootstrapTestProvider::class, RetryBootstrapProvider::class],
        )
        ->withRouting(($routes, $_services) ==> {
            $routes->get(
                '/bootstrapped',
                async $_ ==> new Response('recovered', 200),
            );
        })
        ->create();
    $failed = await $retryApp->handle(new Request('GET', '/bootstrapped'));
    invariant(
        $failed->status === 500 &&
            $retryApp->hasBeenBootstrapped() &&
            !$retryApp->isBooted() &&
            $retrySteps->events === vec['register'],
        'A failed startup keeps completed registrations and remains eligible for retry',
    );
    $recovered = await $retryApp->handle(new Request('GET', '/bootstrapped'));
    invariant(
        $recovered->body === 'recovered' &&
            $retrySteps->attempts === 2 &&
            $retrySteps->events ===
                vec['register', 'retry register', 'boot', 'retry boot'],
        'A later request retries the failed provider without replaying successful registration',
    );

    $directSteps = new BootstrapSteps();
    $direct = Application::configure()
        ->withServices(
            $services ==> $services->instance<BootstrapSteps>($directSteps),
        )
        ->withProviders(vec[BootstrapTestProvider::class])
        ->create();
    $direct->boot();
    invariant(
        $direct->isBooted() && $directSteps->events === vec['register', 'boot'],
        'Direct boot retains configured provider support in its own application',
    );
    await foundation_route_files_contract();
    await foundation_route_file_recovery_contract();
    echo
        "Foundation bootstrap stages, route files and provider recovery passed\n";
}
