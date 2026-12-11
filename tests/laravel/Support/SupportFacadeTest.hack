namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Support\Facades\{Facade, Session, Storage};

/**
 * Port of laravel/framework tests/Support/SupportFacadeTest.php.
 *
 * Facades have no __callStatic: FacadeStub declares bar() as bin/facades
 * would generate it, and its accessor is the service's class name, which
 * names the container entry. The ApplicationStub array is a Container.
 * Left out: the Mockery cases (testShouldReceiveReturnsAMockeryMock,
 * testSpyReturnsAMockerySpy, testShouldReceiveCanBeCalledTwice,
 * testCanBeMockedWithoutUnderlyingInstance,
 * testExpectsReturnsAMockeryMockWithExpectationRequired), since there is no
 * Mockery and no shouldReceive/spy/expects.
 *
 * Added for this port: the generated Storage facade forwards the
 * FilesystemAdapter methods to the default disk, and the Session facade
 * forwards the Store methods to the current request's session, and the
 * Auth facade forwards the AuthManager methods to the bound manager; the
 * Process facade's fake() and pending process methods, and the
 * Notification facade's route() and routes().
 */
final class SupportFacadeTest extends TestCase {
    <<__Override>>
    protected function setUp(): void {
        Facade::clearResolvedInstances();
        FacadeStub::setFacadeApplication(null);
    }

    <<__Override>>
    protected function tearDown(): void {
        Facade::clearResolvedInstances();
        Facade::setFacadeApplication(null);
    }

    public function testFacadeCallsUnderlyingApplication(): void {
        $app = new Container();
        $app->instance<FacadeTestService>(new FacadeTestService());
        FacadeStub::setFacadeApplication($app);
        self::assertSame('baz', FacadeStub::bar());
    }

    public function testFacadeResolvesAgainAfterClearingSpecific(): void {
        $app = new Container();
        $app->bind<FacadeTestService>($_ ==> new FacadeTestService());
        FacadeStub::setFacadeApplication($app);

        // Resolve for the first time
        $first = FacadeStub::getFacadeRoot();
        self::assertSame('baz', FacadeStub::bar());
        self::assertSame($first, FacadeStub::getFacadeRoot());

        // Clear resolved instance and resolve the second time
        FacadeStub::clearResolvedInstance();
        $second = FacadeStub::getFacadeRoot();
        self::assertNotSame($first, $second);

        // Clear resolved instance through parent and resolve the third time
        Facade::clearResolvedInstance(nameof FacadeTestService);
        self::assertNotSame($second, FacadeStub::getFacadeRoot());
    }

    public function testFacadeResolvesAgainAfterClearingAll(): void {
        $app = new Container();
        $app->bind<FacadeTestService>($_ ==> new FacadeTestService());
        FacadeStub::setFacadeApplication($app);

        // Resolve for the first time
        $first = FacadeStub::getFacadeRoot();

        // Clear all resolved instances and resolve a second time
        Facade::clearResolvedInstances();
        self::assertNotSame($first, FacadeStub::getFacadeRoot());
    }

    public function testSwapReplacesTheRootAndTheContainerInstance(): void {
        $app = new Container();
        $app->instance<FacadeTestService>(new FacadeTestService());
        FacadeStub::setFacadeApplication($app);
        $swapped = new FacadeTestService();
        FacadeStub::swap($swapped);
        self::assertSame($swapped, FacadeStub::getFacadeRoot());
        self::assertSame($swapped, $app->make<FacadeTestService>());
        FacadeStub::bar();
        self::assertSame(1, $swapped->calls);
    }

    public function testFacadeWithoutApplicationThrows(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> FacadeStub::bar(),
            'A facade root has not been set.',
        );
    }

    public async function testStorageForwardsAdapterMethodsToTheDefaultDisk(
    ): Awaitable<void> {
        $root =
            \sys_get_temp_dir().'/facade-storage-'.\bin2hex(\random_bytes(4));
        \mkdir($root);
        $manager = new \Illuminate\Filesystem\FilesystemManager(
            'local',
            'http://localhost',
        );
        $manager->set(
            'local',
            new \Illuminate\Filesystem\LocalFilesystemAdapter($root),
        );
        $app = new Container();
        $app->instance<\Illuminate\Filesystem\FilesystemManager>($manager);
        Facade::setFacadeApplication($app);
        try {
            self::assertTrue(await Storage::put('file.txt', 'Hello World'));
            self::assertTrue(await Storage::exists('file.txt'));
            self::assertSame('Hello World', await Storage::get('file.txt'));
            self::assertSame($root.'/file.txt', Storage::path('file.txt'));
            await Storage::delete('file.txt');
            self::assertTrue(await Storage::missing('file.txt'));
        } finally {
            (new \Illuminate\Filesystem\Filesystem())->deleteDirectory($root);
        }
    }

    public function testAuthForwardsManagerMethods(): void {
        $manager =
            new \Illuminate\Auth\AuthManager<\Illuminate\Auth\GenericUser>(
                'web',
                dict[
                    'web' => shape('driver' => 'session'),
                    'api' => shape('driver' => 'session'),
                ],
            );
        Facade::setFacadeApplication(new Container());
        \Illuminate\Support\Facades\Auth::swap($manager);
        self::assertSame(
            'web',
            \Illuminate\Support\Facades\Auth::getDefaultDriver(),
        );
        \Illuminate\Support\Facades\Auth::setDefaultDriver('api');
        self::assertSame('api', $manager->getDefaultDriver());
        self::assertFalse(
            \Illuminate\Support\Facades\Auth::hasResolvedGuards(),
        );
    }

    public async function testProcessFakeAndPendingProcessMethods(
    ): Awaitable<void> {
        $app = new Container();
        $factory = new \Illuminate\Process\Factory();
        $app->instance<\Illuminate\Process\Factory>($factory);
        Facade::setFacadeApplication($app);
        self::assertSame($factory, \Illuminate\Support\Facades\Process::fake());
        $result = await \Illuminate\Support\Facades\Process::when(
            true,
            ($process, $_) ==> $process->path("/tmp"),
        )
            ->run('ls');
        self::assertSame('', $result->output());
        \Illuminate\Support\Facades\Process::assertRan('ls');
    }

    public function testNotificationRoutes(): void {
        $notifiable = \Illuminate\Support\Facades\Notification::route(
            'mail',
            'taylor@laravel.com',
        );
        self::assertSame(
            dict['mail' => 'taylor@laravel.com'],
            $notifiable->routes,
        );
        $notifiable = \Illuminate\Support\Facades\Notification::routes(dict[
            'mail' => 'taylor@laravel.com',
            'sms' => '555',
        ]);
        self::assertSame(
            dict['mail' => 'taylor@laravel.com', 'sms' => '555'],
            $notifiable->routes,
        );
    }

    public async function testSessionForwardsStoreMethodsToTheCurrentRequest(
    ): Awaitable<void> {
        $session = new \Illuminate\Session\Store(
            'session',
            new \Illuminate\Session\ArraySessionHandler(120),
        );
        $request = new \Illuminate\Http\Request('GET', '/');
        $request->setLaravelSession($session);
        await \Illuminate\Pagination\PaginationState::resolveUsing(
            $request,
            async () ==> {
                Session::put('name', 'Taylor');
                self::assertSame('Taylor', Session::get('name'));
                self::assertTrue(Session::has('name'));
            },
        );
        self::assertSame('Taylor', $session->get('name'));
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> Session::get('name'),
            'Session store not set on request.',
        );
    }
}

final class FacadeStub extends Facade {
    <<__Override>>
    protected static function getFacadeAccessor(): string {
        return nameof FacadeTestService;
    }

    <<__Override>>
    public static function getFacadeRoot(): FacadeTestService {
        return static::resolveFacadeInstance<FacadeTestService>();
    }

    public static function swap(FacadeTestService $instance): void {
        static::swapInstance<FacadeTestService>($instance);
    }

    public static function bar(): string {
        return static::getFacadeRoot()->bar();
    }
}

final class FacadeTestService {
    public int $calls = 0;

    public function bar(): string {
        $this->calls++;
        return 'baz';
    }
}

<<__EntryPoint>>
async function laravel_support_facade_test(): Awaitable<void> {
    await (new SupportFacadeTest())->run();
}
