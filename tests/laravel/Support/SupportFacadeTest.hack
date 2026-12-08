namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Support\Facades\Facade;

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
