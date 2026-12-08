namespace Hacklar\Test\Laravel\Container;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;

/**
 * Port of laravel/framework tests/Container/AfterResolvingAttributeCallbackTest.php.
 *
 * The class-attribute cases are ported: the container reads a resolved
 * object's class attributes with ReflectionClass::getAttributeClass. The
 * classes are bound with factories, and the factory gives the constructor
 * value that Laravel's needs('$value') contextual binding supplies.
 *
 * Left out: testCallbackIsCalledAfterDependencyResolutionWithAttribute and
 * testCallbackIsCalledOnAppCall, which read attributes on constructor and
 * closure parameters; the container does not reflect on parameters.
 */
final class AfterResolvingAttributeCallbackTest extends TestCase {
    public function testCallbackIsCalledAfterClassWithAttributeIsResolved(
    ): void {
        $container = new Container();
        $container->bind<HasBootable>($_ ==> new HasBootable());

        $container->afterResolvingAttribute<Bootable>(
            ($_, $instance, $_container) ==> {
                if ($instance is HasBootable) $instance->booting();
            },
        );

        $instance = $container->make<HasBootable>();
        self::assertInstanceOf(HasBootable::class, $instance);
        self::assertTrue($instance->hasBooted);
    }

    public function testCallbackIsCalledAfterClassWithConstructorAndAttributeIsResolved(
    ): void {
        $container = new Container();

        $container->afterResolvingAttribute<ConfiguresClass>(
            ($attribute, $class, $_container) ==> {
                ($class as HasSelfConfiguringAttributeAndConstructor)->value =
                    $attribute->value;
            },
        );

        $container->bind<HasSelfConfiguringAttributeAndConstructor>(
            $_ ==> new HasSelfConfiguringAttributeAndConstructor(
                'no-the-right-value',
            ),
        );

        $instance =
            $container->make<HasSelfConfiguringAttributeAndConstructor>();
        self::assertInstanceOf(
            HasSelfConfiguringAttributeAndConstructor::class,
            $instance,
        );
        self::assertSame('the-right-value', $instance->value);
    }

    public function testCallbackIsNotCalledForClassesWithoutTheAttribute(
    ): void {
        $container = new Container();
        $container->bind<HasBootable>($_ ==> new HasBootable());
        $called = new \HH\Lib\Ref(false);

        $container->afterResolvingAttribute<ConfiguresClass>(
            ($_attribute, $_class, $_container) ==> {
                $called->value = true;
            },
        );

        $container->make<HasBootable>();
        self::assertFalse($called->value);
    }
}

final class ConfiguresClass implements \HH\ClassAttribute {
    public function __construct(public string $value) {}
}

<<ConfiguresClass('the-right-value')>>
final class HasSelfConfiguringAttributeAndConstructor {
    public function __construct(public string $value) {}
}

final class Bootable implements \HH\ClassAttribute {}

<<Bootable>>
final class HasBootable {
    public bool $hasBooted = false;

    public function booting(): void {
        $this->hasBooted = true;
    }
}

<<__EntryPoint>>
async function laravel_container_after_resolving_attribute_callback_test(
): Awaitable<void> {
    await (new AfterResolvingAttributeCallbackTest())->run();
}
