namespace Hacklar\Test\Laravel\Integration\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Support\Manager;

enum ManagerTestDriverName: string as string {
    MyDriver = 'my_driver';
}

// The upstream Fixtures\NullableManager: no default driver.
final class ManagerTestNullableManager extends Manager<nonnull> {
    <<__Override>>
    public function getDefaultDriver(): ?string {
        return null;
    }
}

// The anonymous manager of managerWithDefault(): createMyDriverDriver()
// becomes the 'my_driver' case of createNamedDriver().
final class ManagerTestDefaultManager extends Manager<nonnull> {
    public function __construct(
        Container $container,
        protected ?string $default,
    ) {
        parent::__construct($container);
    }

    <<__Override>>
    public function getDefaultDriver(): ?string {
        return $this->default;
    }

    <<__Override>>
    protected function createNamedDriver(string $driver): nonnull {
        if ($driver === 'my_driver') return 'created';
        return parent::createNamedDriver($driver);
    }
}

final class ManagerTestCustomDriver {
    public function __construct(private nonnull $object) {}

    public function invoke(
        \Illuminate\Contracts\Container\Container $_container,
    ): nonnull {
        return $this->object;
    }
}

/**
 * Port of laravel/framework tests/Integration/Support/ManagerTest.php.
 *
 * Backed enum driver names are a Hack enum declared `as string`, so they
 * are the driver names themselves. Hack closures cannot be rebound, so the
 * custom creator of testCustomDriverClosureBoundObjectIsManager captures the
 * manager instead of returning $this, and the invokable creator is passed
 * as a method reference (the first-class callable syntax).
 *
 * Left out: testUnitEnumDriverCanBeResolved and
 * testDefaultDriverCanBeUnitEnum, since Hack enums always have values and
 * there is no pure (unit) enum to name a driver by its case name.
 */
final class ManagerTest extends TestCase {
    public function testDefaultDriverCannotBeNull(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> (new ManagerTestNullableManager(new Container()))->driver(),
        );
    }

    public function testCustomDriverClosureBoundObjectIsManager(): void {
        $manager = new ManagerTestNullableManager(new Container());
        $manager->extend(nameof ManagerTest, $_ ==> $manager);
        self::assertSame($manager, $manager->driver(nameof ManagerTest));
    }

    public function testCustomDriverStaticClosure(): void {
        $manager = new ManagerTestNullableManager(new Container());
        $driver = new \stdClass();

        $manager->extend(nameof ManagerTest, $_ ==> $driver);
        self::assertSame($driver, $manager->driver(nameof ManagerTest));
    }

    public function testInvokableObjectDriverClosure(): void {
        $manager = new ManagerTestNullableManager(new Container());
        $driver = new \stdClass();
        $creator = new ManagerTestCustomDriver($driver);

        $manager->extend(nameof ManagerTest, $c ==> $creator->invoke($c));
        self::assertSame($driver, $manager->driver(nameof ManagerTest));
    }

    public function testEnumDriverCanBeResolved(): void {
        $manager = new ManagerTestNullableManager(new Container());
        $driver = new \stdClass();

        $manager->extend('my_driver', $_ ==> $driver);
        self::assertSame(
            $driver,
            $manager->driver(ManagerTestDriverName::MyDriver),
        );
    }

    public function testEnumDriverIsCached(): void {
        $manager = new ManagerTestNullableManager(new Container());

        $manager->extend('my_driver', $_ ==> new \stdClass());

        $driver1 = $manager->driver(ManagerTestDriverName::MyDriver);
        $driver2 = $manager->driver(ManagerTestDriverName::MyDriver);

        self::assertSame($driver1, $driver2);
    }

    public function testEnumDriverMatchesStringDriver(): void {
        $manager = new ManagerTestNullableManager(new Container());

        $manager->extend('my_driver', $_ ==> new \stdClass());

        $fromEnum = $manager->driver(ManagerTestDriverName::MyDriver);
        $fromString = $manager->driver('my_driver');

        self::assertSame($fromEnum, $fromString);
    }

    public function testDefaultDriverCanBeBackedEnum(): void {
        $manager = new ManagerTestDefaultManager(
            new Container(),
            ManagerTestDriverName::MyDriver,
        );
        $driver = new \stdClass();

        $manager->extend('my_driver', $_ ==> $driver);

        self::assertSame($driver, $manager->driver());
        self::assertSame($driver, $manager->driver('my_driver'));
        self::assertSame(dict['my_driver' => $driver], $manager->getDrivers());
    }

    public function testDefaultEnumDriverUsesCreateMethod(): void {
        $manager = new ManagerTestDefaultManager(
            new Container(),
            ManagerTestDriverName::MyDriver,
        );

        self::assertSame('created', $manager->driver());
    }
}

<<__EntryPoint>>
async function laravel_integration_support_manager_test(): Awaitable<void> {
    await (new ManagerTest())->run();
}
