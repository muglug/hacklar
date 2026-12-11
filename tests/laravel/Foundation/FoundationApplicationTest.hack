namespace Hacklar\Test\Laravel\Foundation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\Application;
use type Illuminate\Support\ServiceProvider;

final class ApplicationBasicServiceProviderStub extends ServiceProvider {}

final class ApplicationOtherServiceProviderStub extends ServiceProvider {}

final class ApplicationDeferredService {
    public function __construct(public string $value) {}
}

final class ApplicationDeferredSharedService {}

final class ApplicationCountedService {}

final class ApplicationFactoryCounter {
    public function __construct(public int $value) {}
}

final class ApplicationSecondService {
    public function __construct(public string $value) {}
}

/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's SampleInterface fixture. */
interface ApplicationSampleInterface {
    public function getPrimitive(): string;
}

final class ApplicationSampleImplementation
    implements ApplicationSampleInterface {
    public function __construct(private string $primitive) {}

    public function getPrimitive(): string {
        return $this->primitive;
    }
}

final class ApplicationDeferredServiceProviderStub extends ServiceProvider {
    public static bool $initialized = false;

    <<__Override>>
    public function register(): void {
        self::$initialized = true;
        $this->app->bind<ApplicationDeferredService>(
            $_ ==> new ApplicationDeferredService('foo'),
        );
    }
}

final class ApplicationDeferredSharedServiceProviderStub
    extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $this->app->singleton<ApplicationDeferredSharedService>(
            $_ ==> new ApplicationDeferredSharedService(),
        );
    }
}

final class ApplicationDeferredServiceProviderCountStub
    extends ServiceProvider {
    public static int $count = 0;

    <<__Override>>
    public function register(): void {
        self::$count++;
        $this->app->singleton<ApplicationCountedService>(
            $_ ==> new ApplicationCountedService(),
        );
    }
}

final class ApplicationFactoryProviderStub extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $count = new \HH\Lib\Ref(0);
        $this->app->bind<ApplicationFactoryCounter>($_ ==> {
            $count->value++;
            return new ApplicationFactoryCounter($count->value);
        });
    }
}

final class ApplicationMultiProviderStub extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $this->app->singleton<ApplicationDeferredService>(
            $_ ==> new ApplicationDeferredService('foo'),
        );
        $this->app->singleton<ApplicationSecondService>(
            $container ==> new ApplicationSecondService(
                $container->make<ApplicationDeferredService>()->value.'bar',
            ),
        );
    }
}

final class InterfaceToImplementationDeferredServiceProvider
    extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $this->app->bind<ApplicationSampleInterface>(
            $container ==> $container->make<ApplicationSampleImplementation>(),
        );
    }
}

final class SampleImplementationDeferredServiceProvider
    extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $this->app->bind<ApplicationSampleImplementation>(
            $_ ==> new ApplicationSampleImplementation('foo'),
        );
    }
}

/**
 * Port of laravel/framework tests/Foundation/FoundationApplicationTest.php.
 *
 * Services are keyed by type, so the deferred "foo" and "bar" services are
 * small classes and setDeferredServices() maps class names to providers.
 * Providers bind their services in register() (Laravel's $bindings and
 * $singletons properties build classes by name). Callbacks count through
 * captured state rather than references.
 *
 * Added for this port: registerDeferredProvider with a service name,
 * removeDeferredServices, the contract binding, getInstance/setInstance,
 * shouldSkipMiddleware and dontMergeFrameworkConfiguration.
 *
 * Left out: testSetLocaleSetsLocaleAndFiresLocaleChangedEvent (covered by
 * the translation tests), testClassesAreBoundWhenServiceProviderIsRegistered
 * and testSingletonsAreCreatedWhenServiceProviderIsRegistered (the
 * $bindings/$singletons properties need autowiring),
 * testDeferredServiceDontRunWhenInstanceSet's string instance (kept with a
 * typed instance), testEnvironment* and testEnvironmentHelpers (covered by
 * FoundationEnvironmentDetectorTest; the environment is read from the
 * process), testDebugHelper (APP_DEBUG is read from the process
 * environment), testMethodAfterLoadingEnvironmentAddsClosure,
 * testBeforeBootstrappingAddsClosure and testAfterBootstrappingAddsClosure
 * (Laravel inspects event listener names; these run the callbacks through
 * bootstrapWith instead, which LoadEnvironmentVariables would need a .env
 * file for), testTerminationCallbacksCanAcceptAtNotation (no Class@method
 * strings), testGetNamespace (fixture apps), the cache path cases (covered
 * by the bootstrap tests), testMacroable, testMergingConfig (no config
 * file merge), and the route and event cache cases. The abort cases
 * catch Hacklar\HttpError, which carries the status and headers that
 * NotFoundHttpException and HttpException do.
 *
 * Left out by name:
 * - Providers whose register() is inherited unfilled, discovered by method
 *   reflection:
 *   testServiceProvidersAreCorrectlyRegisteredWhenRegisterMethodIsNotFilled.
 * - Backed-enum environments (the environment is a string read from the
 *   process): testEnvironmentWithEnums.
 * - The null-base-path and Windows variants (the base path is inferred, and
 *   paths are POSIX):
 *   testEnvPathsAreUsedAndMadeAbsoluteForCachePathsWhenSpecifiedAsRelativeWithNullBasePath,
 *   testEnvPathsAreAbsoluteInWindows.
 * - Route and event caches held as container instances (the caches are
 *   files; routesAreCached() and eventsAreCached() check them):
 *   test_routes_are_cached,
 *   test_routes_are_not_cached_by_instance_falls_back_to_file,
 *   test_events_are_cached_uses_container_instance,
 *   test_events_are_cached_checks_filesystem_if_not_set.
 */
final class FoundationApplicationTest extends TestCase {
    public function testServiceProvidersAreCorrectlyRegistered(): void {
        $app = new Application('/base');
        $provider = new ApplicationBasicServiceProviderStub($app);
        $app->register($provider);
        self::assertArrayHasKey(
            nameof ApplicationBasicServiceProviderStub,
            $app->getLoadedProviders(),
        );
    }

    public function testServiceProvidersCouldBeLoaded(): void {
        $app = new Application('/base');
        $app->register(new ApplicationBasicServiceProviderStub($app));
        self::assertTrue(
            $app->providerIsLoaded(nameof ApplicationBasicServiceProviderStub),
        );
        self::assertFalse(
            $app->providerIsLoaded(nameof ApplicationOtherServiceProviderStub),
        );
    }

    public function testDeferredServicesMarkedAsBound(): void {
        $app = new Application('/base');
        $app->setDeferredServices(dict[
            nameof ApplicationDeferredService =>
                ApplicationDeferredServiceProviderStub::class,
        ]);
        self::assertTrue($app->bound<ApplicationDeferredService>());
        self::assertSame(
            'foo',
            $app->make<ApplicationDeferredService>()->value,
        );
    }

    public function testDeferredServicesAreSharedProperly(): void {
        $app = new Application('/base');
        $app->setDeferredServices(dict[
            nameof ApplicationDeferredSharedService =>
                ApplicationDeferredSharedServiceProviderStub::class,
        ]);
        self::assertTrue($app->bound<ApplicationDeferredSharedService>());
        $one = $app->make<ApplicationDeferredSharedService>();
        $two = $app->make<ApplicationDeferredSharedService>();
        self::assertSame($one, $two);
    }

    public function testDeferredServicesCanBeExtended(): void {
        $app = new Application('/base');
        $app->setDeferredServices(dict[
            nameof ApplicationDeferredService =>
                ApplicationDeferredServiceProviderStub::class,
        ]);
        $app->extend<ApplicationDeferredService>(
            ($instance, $_) ==>
                new ApplicationDeferredService($instance->value.'bar'),
        );
        self::assertSame(
            'foobar',
            $app->make<ApplicationDeferredService>()->value,
        );
    }

    public function testDeferredServiceProviderIsRegisteredOnlyOnce(): void {
        ApplicationDeferredServiceProviderCountStub::$count = 0;
        $app = new Application('/base');
        $app->setDeferredServices(dict[
            nameof ApplicationCountedService =>
                ApplicationDeferredServiceProviderCountStub::class,
        ]);
        $obj = $app->make<ApplicationCountedService>();
        self::assertSame($obj, $app->make<ApplicationCountedService>());
        self::assertEquals(
            1,
            ApplicationDeferredServiceProviderCountStub::$count,
        );
    }

    public function testDeferredServiceDontRunWhenInstanceSet(): void {
        ApplicationDeferredServiceProviderStub::$initialized = false;
        $app = new Application('/base');
        $app->setDeferredServices(dict[
            nameof ApplicationDeferredService =>
                ApplicationDeferredServiceProviderStub::class,
        ]);
        $app->instance<ApplicationDeferredService>(
            new ApplicationDeferredService('bar'),
        );
        self::assertSame(
            'bar',
            $app->make<ApplicationDeferredService>()->value,
        );
        self::assertFalse(ApplicationDeferredServiceProviderStub::$initialized);
    }

    public function testDeferredServicesAreLazilyInitialized(): void {
        ApplicationDeferredServiceProviderStub::$initialized = false;
        $app = new Application('/base');
        $app->setDeferredServices(dict[
            nameof ApplicationDeferredService =>
                ApplicationDeferredServiceProviderStub::class,
        ]);
        self::assertTrue($app->bound<ApplicationDeferredService>());
        self::assertFalse(ApplicationDeferredServiceProviderStub::$initialized);
        $app->extend<ApplicationDeferredService>(
            ($instance, $_) ==>
                new ApplicationDeferredService($instance->value.'bar'),
        );
        self::assertFalse(ApplicationDeferredServiceProviderStub::$initialized);
        self::assertSame(
            'foobar',
            $app->make<ApplicationDeferredService>()->value,
        );
        self::assertTrue(ApplicationDeferredServiceProviderStub::$initialized);
    }

    public function testDeferredServicesCanRegisterFactories(): void {
        $app = new Application('/base');
        $app->setDeferredServices(dict[
            nameof ApplicationFactoryCounter =>
                ApplicationFactoryProviderStub::class,
        ]);
        self::assertTrue($app->bound<ApplicationFactoryCounter>());
        self::assertEquals(1, $app->make<ApplicationFactoryCounter>()->value);
        self::assertEquals(2, $app->make<ApplicationFactoryCounter>()->value);
        self::assertEquals(3, $app->make<ApplicationFactoryCounter>()->value);
    }

    public function testSingleProviderCanProvideMultipleDeferredServices(
    ): void {
        $app = new Application('/base');
        $app->setDeferredServices(dict[
            nameof ApplicationDeferredService =>
                ApplicationMultiProviderStub::class,
            nameof ApplicationSecondService =>
                ApplicationMultiProviderStub::class,
        ]);
        self::assertSame(
            'foo',
            $app->make<ApplicationDeferredService>()->value,
        );
        self::assertSame(
            'foobar',
            $app->make<ApplicationSecondService>()->value,
        );
    }

    public function testDeferredServiceIsLoadedWhenAccessingImplementationThroughInterface(
    ): void {
        $app = new Application('/base');
        $app->setDeferredServices(dict[
            nameof ApplicationSampleInterface =>
                InterfaceToImplementationDeferredServiceProvider::class,
            nameof ApplicationSampleImplementation =>
                SampleImplementationDeferredServiceProvider::class,
        ]);
        self::assertSame(
            'foo',
            $app->make<ApplicationSampleInterface>()->getPrimitive(),
        );
    }

    public function testRegisterDeferredProviderForgetsTheService(): void {
        ApplicationDeferredServiceProviderStub::$initialized = false;
        $app = new Application('/base');
        $app->setDeferredServices(dict[
            nameof ApplicationDeferredService =>
                ApplicationDeferredServiceProviderStub::class,
        ]);
        $app->registerDeferredProvider(
            ApplicationDeferredServiceProviderStub::class,
            nameof ApplicationDeferredService,
        );
        self::assertTrue(ApplicationDeferredServiceProviderStub::$initialized);
        self::assertEmpty($app->getDeferredServices());
        self::assertTrue(
            $app->providerIsLoaded(
                nameof ApplicationDeferredServiceProviderStub,
            ),
        );
    }

    public function testRemoveDeferredServices(): void {
        $app = new Application('/base');
        $app->setDeferredServices(dict[
            nameof ApplicationDeferredService =>
                ApplicationDeferredServiceProviderStub::class,
            nameof ApplicationCountedService =>
                ApplicationDeferredServiceProviderCountStub::class,
        ]);
        $app->removeDeferredServices(vec[ApplicationDeferredService::class]);
        self::assertSame(
            vec[ApplicationCountedService::class],
            \HH\Lib\Vec\keys($app->getDeferredServices()),
        );
        self::assertFalse($app->bound<ApplicationDeferredService>());
    }

    public async function testTerminationTests(): Awaitable<void> {
        $app = new Application('/base');
        $result = new \HH\Lib\Ref(vec[]);
        foreach (vec[1, 2, 3] as $n)
            $app->terminating(async () ==> {
                $result->value[] = $n;
            });
        await $app->terminate();
        self::assertEquals(vec[1, 2, 3], $result->value);
    }

    public function testBootingCallbacks(): void {
        $application = new Application('/base');
        $counter = new \HH\Lib\Ref(0);
        $closure = (Application $app) ==> {
            $counter->value++;
            self::assertSame($application, $app);
        };
        $application->booting($closure);
        $application->booting($closure);
        $application->boot();
        self::assertEquals(2, $counter->value);
    }

    public function testBootedCallbacks(): void {
        $application = new Application('/base');
        $counter = new \HH\Lib\Ref(0);
        $closure = (Application $app) ==> {
            $counter->value++;
            self::assertSame($application, $app);
        };
        $application->booting($closure);
        $application->booted($closure);
        $application->booted($closure);
        $application->boot();
        self::assertEquals(3, $counter->value);
        $application->booted($closure);
        self::assertEquals(4, $counter->value);
    }

    public function testUseConfigPath(): void {
        $app = new Application('/base');
        $app->useConfigPath('/custom/config');
        self::assertSame('/custom/config', $app->configPath());
        self::assertSame('/custom/config/app.php', $app->configPath('app.php'));
    }

    public function testCoreContainerAliasesAreRegisteredByDefault(): void {
        $app = new Application('/base');
        self::assertSame(
            $app,
            $app->make<\Illuminate\Contracts\Foundation\Application>(),
        );
        self::assertSame(
            $app->make<\Illuminate\Foundation\Http\Kernel>(),
            $app->make<\Illuminate\Contracts\Http\Kernel>(),
        );
        self::assertSame(
            $app->make<\Illuminate\Foundation\Console\Kernel>(),
            $app->make<\Illuminate\Contracts\Console\Kernel>(),
        );
    }

    public function testTheNewestApplicationIsTheGlobalInstance(): void {
        $first = new Application('/first');
        $second = new Application('/second');
        self::assertSame($second, Application::getInstance());
        self::assertSame(
            $second,
            \Illuminate\Container\Container::getInstance(),
        );
        Application::setInstance($first);
        self::assertSame($first, Application::getInstance());
        self::assertSame(
            $first,
            \Illuminate\Container\Container::getInstance(),
        );
    }

    public function testShouldSkipMiddleware(): void {
        $app = new Application('/base');
        self::assertFalse($app->shouldSkipMiddleware());
        $app->instance<\HackCompat\Foundation\MiddlewareDisabled>(
            new \HackCompat\Foundation\MiddlewareDisabled(),
        );
        self::assertTrue($app->shouldSkipMiddleware());
    }

    public function testFrameworkConfigurationMergeCanBeTurnedOff(): void {
        $app = new Application('/base');
        self::assertTrue($app->shouldMergeFrameworkConfiguration());
        $app->dontMergeFrameworkConfiguration();
        self::assertFalse($app->shouldMergeFrameworkConfiguration());
    }

    public function testAbortThrowsNotFoundHttpException(): void {
        $app = new Application('/base');
        try {
            $app->abort(404, 'Page was not found');
        } catch (\Hacklar\HttpError $e) {
            self::assertSame(404, $e->status);
            self::assertSame('Page was not found', $e->getMessage());
        }
    }

    public function testAbortThrowsHttpException(): void {
        $app = new Application('/base');
        try {
            $app->abort(400, 'Request is bad');
        } catch (\Hacklar\HttpError $e) {
            self::assertSame(400, $e->status);
            self::assertSame('Request is bad', $e->getMessage());
        }
    }

    public function testAbortAcceptsHeaders(): void {
        $app = new Application('/base');
        try {
            $app->abort(400, 'Bad request', dict['X-FOO' => 'BAR']);
        } catch (\Hacklar\HttpError $e) {
            self::assertSame(dict['X-FOO' => 'BAR'], $e->headers);
        }
    }

    private static function cachePaths(Application $app): vec<string> {
        return vec[
            $app->getCachedPackagesPath(),
            $app->getCachedConfigPath(),
            $app->getCachedRoutesPath(),
            $app->getCachedEventsPath(),
        ];
    }

    private static function withCacheEnv(
        string $prefix,
        (function(): void) $callback,
    ): void {
        $keys = dict[
            'APP_PACKAGES_CACHE' => 'packages.php',
            'APP_CONFIG_CACHE' => 'config.php',
            'APP_ROUTES_CACHE' => 'routes.php',
            'APP_EVENTS_CACHE' => 'events.php',
        ];
        foreach ($keys as $key => $file)
            \putenv($key.'='.$prefix.$file);
        try {
            $callback();
        } finally {
            foreach ($keys as $key => $_)
                \putenv($key);
        }
    }

    public function testCachePathsResolveToBootstrapCacheDirectory(): void {
        self::assertSame(
            vec[
                '/base/path/bootstrap/cache/packages.php',
                '/base/path/bootstrap/cache/config.php',
                '/base/path/bootstrap/cache/routes-v7.php',
                '/base/path/bootstrap/cache/events.php',
            ],
            self::cachePaths(new Application('/base/path')),
        );
    }

    public function testEnvPathsAreUsedForCachePathsWhenSpecified(): void {
        self::withCacheEnv(
            '/absolute/path/',
            () ==> self::assertSame(
                vec[
                    '/absolute/path/packages.php',
                    '/absolute/path/config.php',
                    '/absolute/path/routes.php',
                    '/absolute/path/events.php',
                ],
                self::cachePaths(new Application('/base/path')),
            ),
        );
    }

    public function testEnvPathsAreUsedAndMadeAbsoluteForCachePathsWhenSpecifiedAsRelative(
    ): void {
        self::withCacheEnv(
            'relative/path/',
            () ==> self::assertSame(
                vec[
                    '/base/path/relative/path/packages.php',
                    '/base/path/relative/path/config.php',
                    '/base/path/relative/path/routes.php',
                    '/base/path/relative/path/events.php',
                ],
                self::cachePaths(new Application('/base/path')),
            ),
        );
    }
}

<<__EntryPoint>>
async function laravel_foundation_foundation_application_test(
): Awaitable<void> {
    await (new FoundationApplicationTest())->run();
}
