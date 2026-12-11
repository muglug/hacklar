namespace Hacklar\Test\Laravel\Foundation;

use namespace HH\Lib\C;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};

/**
 * Port of laravel/framework tests/Foundation/FoundationApplicationBuilderTest.php.
 *
 * The superglobals are read through \HH\global_get, so the cases set them
 * with \HH\global_set. Laravel checks the kernel for the
 * PrefersJsonResponses class; Hack middleware are closures, so the cases
 * boot the application and count its global middleware, and the enabled
 * case also sends a request through it to see the Accept header change.
 *
 * The withSchedule, withBroadcasting, registered, booting and booted cases
 * are Hack additions covering the builder methods Laravel exercises only
 * through applications.
 *
 * Left out: testBaseDirectoryWithComposer (the base path falls back to the
 * working directory; there is no Composer ClassLoader to locate).
 */
final class FoundationApplicationBuilderTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        foreach (vec['_ENV', '_SERVER'] as $name) {
            $global = \HH\global_get($name);
            if ($global is dict<_, _>) {
                unset($global['APP_BASE_PATH']);
                unset($global['LARAVEL_STORAGE_PATH']);
                \HH\global_set($name, $global);
            }
        }
    }

    public function testBaseDirectoryWithArg(): void {
        self::setGlobal('_ENV', 'APP_BASE_PATH', __DIR__.'/as-env');

        $app = Application::configure(__DIR__.'/as-arg')->create();

        self::assertSame(__DIR__.'/as-arg', $app->basePath());
    }

    public function testBaseDirectoryWithEnv(): void {
        self::setGlobal('_ENV', 'APP_BASE_PATH', __DIR__.'/as-env');

        $app = Application::configure()->create();

        self::assertSame(__DIR__.'/as-env', $app->basePath());
    }

    public function testStoragePathWithGlobalEnvVariable(): void {
        self::setGlobal('_ENV', 'LARAVEL_STORAGE_PATH', __DIR__.'/env-storage');

        $app = Application::configure()->create();

        self::assertSame(__DIR__.'/env-storage', $app->storagePath());
    }

    public function testStoragePathWithGlobalServerVariable(): void {
        self::setGlobal(
            '_SERVER',
            'LARAVEL_STORAGE_PATH',
            __DIR__.'/server-storage',
        );

        $app = Application::configure()->create();

        self::assertSame(__DIR__.'/server-storage', $app->storagePath());
    }

    public function testStoragePathPrefersEnvVariable(): void {
        self::setGlobal('_ENV', 'LARAVEL_STORAGE_PATH', __DIR__.'/env-storage');
        self::setGlobal(
            '_SERVER',
            'LARAVEL_STORAGE_PATH',
            __DIR__.'/server-storage',
        );

        $app = Application::configure()->create();

        self::assertSame(__DIR__.'/env-storage', $app->storagePath());
    }

    public function testStoragePathBasedOnBasePath(): void {
        $app = Application::configure()->create();

        self::assertSame(
            $app->basePath().\DIRECTORY_SEPARATOR.'storage',
            $app->storagePath(),
        );
    }

    public function testStoragePathCanBeCustomized(): void {
        self::setGlobal('_ENV', 'LARAVEL_STORAGE_PATH', __DIR__.'/env-storage');

        $app = Application::configure()->create();
        $app->useStoragePath(__DIR__.'/custom-storage');

        self::assertSame(__DIR__.'/custom-storage', $app->storagePath());
    }

    public function testPrefersJsonResponsesIsFluent(): void {
        $builder = Application::configure();

        self::assertSame($builder, $builder->prefersJsonResponses());
        self::assertSame($builder, $builder->prefersJsonResponses(false));
    }

    public async function testPrefersJsonResponsesRegistersMiddlewareWhenEnabled(
    ): Awaitable<void> {
        $app = Application::configure()->prefersJsonResponses()->create();
        $app->boot();

        $middleware = $app->getGlobalMiddleware();
        self::assertCount(1, $middleware);
        $first = C\firstx($middleware);
        invariant(!($first is \Hacklar\TerminableMiddleware), 'a closure');
        $request = new Request('GET', '/');
        await $first(
            $request,
            async $request ==> new Response($request->header('Accept') ?? ''),
        );
        self::assertSame('application/json', $request->header('Accept'));
    }

    public function testPrefersJsonResponsesDefaultsToDisabled(): void {
        $app = Application::configure()->create();
        $app->boot();

        self::assertCount(0, $app->getGlobalMiddleware());
    }

    public function testPrefersJsonResponsesIsIdempotentWhenCalledMultipleTimes(
    ): void {
        $app = Application::configure()
            ->prefersJsonResponses()
            ->prefersJsonResponses()
            ->create();
        $app->boot();

        self::assertCount(1, $app->getGlobalMiddleware());
    }

    public function testPrefersJsonResponsesFalseDoesNotRegisterMiddleware(
    ): void {
        $app = Application::configure()->prefersJsonResponses(false)->create();
        $app->boot();

        self::assertCount(0, $app->getGlobalMiddleware());
    }

    public function testLifecycleCallbacksAreForwardedToTheApplication(): void {
        $calls = new \HH\Lib\Ref(vec<string>[]);
        $app = Application::configure()
            ->registered($_ ==> {
                $calls->value[] = 'registered';
            })
            ->booting($_ ==> {
                $calls->value[] = 'booting';
            })
            ->booted($_ ==> {
                $calls->value[] = 'booted';
            })
            ->create();
        $app->registerConfiguredProviders();
        $app->boot();

        self::assertSame(vec['registered', 'booting', 'booted'], $calls->value);
    }

    public function testWithScheduleRunsOnceForTheResolvedSchedule(): void {
        $seen = new \HH\Lib\Ref(vec<\Illuminate\Console\Scheduling\Schedule>[]);
        $app = Application::configure()
            ->withSchedule($schedule ==> {
                $seen->value[] = $schedule;
            })
            ->create();
        $app->instance<\Illuminate\Contracts\Cache\Factory>(
            new \Illuminate\Cache\CacheManager($app),
        );
        $app->singleton<\Illuminate\Console\Scheduling\Schedule>(
            $services ==>
                new \Illuminate\Console\Scheduling\Schedule(null, $services),
        );

        $schedule = $app->get<\Illuminate\Console\Scheduling\Schedule>();
        $app->get<\Illuminate\Console\Scheduling\Schedule>();

        self::assertSame(vec[$schedule], $seen->value);
    }

    public function testWithBroadcastingRegistersRoutesAndChannelsWhenBooted(
    ): void {
        $registered =
            new \HH\Lib\Ref(vec<\Illuminate\Broadcasting\BroadcastManager>[]);
        $app = Application::configure()
            ->withBroadcasting(
                $manager ==> {
                    $registered->value[] = $manager;
                },
                shape('middleware' => vec[]),
            )
            ->create();
        $manager = new \Illuminate\Broadcasting\BroadcastManager($app);
        $app->instance<\Illuminate\Broadcasting\BroadcastManager>($manager);
        $app->boot();

        self::assertSame(vec[$manager], $registered->value);
        self::assertTrue(
            C\any(
                $app->routes(),
                $route ==> $route->uri() === '/broadcasting/auth',
            ),
        );
    }

    private static function setGlobal(
        string $name,
        string $key,
        string $value,
    ): void {
        $global = \HH\global_get($name);
        $global = $global is dict<_, _> ? $global : dict[];
        $global[$key] = $value;
        \HH\global_set($name, $global);
    }
}

<<__EntryPoint>>
async function laravel_foundation_application_builder_test(): Awaitable<void> {
    await (new FoundationApplicationBuilderTest())->run();
}
