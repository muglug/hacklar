namespace Hacklar\Test\Laravel\Container;

use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Container\Container;

/**
 * Port of laravel/framework tests/Container/ContainerExtendTest.php.
 *
 * Services are keyed by class, so the string keys ('foo', 'something')
 * become small classes, ArrayAccess assignment becomes bind() and
 * unset($container['foo']) becomes forgetInstance(). stdClass properties
 * become ExtendBox fields. testExtendIsLazyInitialized binds the stub
 * with an explicit factory: the container does not autowire.
 */
final class ContainerExtendTest extends TestCase {
    public function testExtendedBindings(): void {
        $container = new Container();
        $container->bind<ExtendString>($_ ==> new ExtendString('foo'));
        $container->extend<ExtendString>(
            ($old, $_container) ==> new ExtendString($old->value.'bar'),
        );
        self::assertSame('foobar', $container->make<ExtendString>()->value);

        $container = new Container();
        $container->singleton<ExtendBox>($_ ==> {
            $box = new ExtendBox();
            $box->name = 'taylor';
            return $box;
        });
        $container->extend<ExtendBox>(($old, $_container) ==> {
            $old->age = 26;
            return $old;
        });
        $result = $container->make<ExtendBox>();
        self::assertSame('taylor', $result->name);
        self::assertEquals(26, $result->age);
        self::assertSame($result, $container->make<ExtendBox>());
    }

    public function testExtendInstancesArePreserved(): void {
        $container = new Container();
        $container->bind<ExtendBox>($_ ==> {
            $box = new ExtendBox();
            $box->foo = 'bar';
            return $box;
        });
        $box = new ExtendBox();
        $box->foo = 'foo';
        $container->instance<ExtendBox>($box);
        $container->extend<ExtendBox>(($box, $_container) ==> {
            $box->bar = 'baz';
            return $box;
        });
        $container->extend<ExtendBox>(($box, $_container) ==> {
            $box->baz = 'foo';
            return $box;
        });

        self::assertSame('foo', $container->make<ExtendBox>()->foo);
        self::assertSame('baz', $container->make<ExtendBox>()->bar);
        self::assertSame('foo', $container->make<ExtendBox>()->baz);
    }

    public function testExtendIsLazyInitialized(): void {
        ExtendLazyStub::$initialized = false;

        $container = new Container();
        $container->bind<ExtendLazyStub>($_ ==> new ExtendLazyStub());
        $container->extend<ExtendLazyStub>(($stub, $_container) ==> {
            $stub->init();
            return $stub;
        });
        self::assertFalse(ExtendLazyStub::$initialized);
        $container->make<ExtendLazyStub>();
        self::assertTrue(ExtendLazyStub::$initialized);
    }

    public function testExtendCanBeCalledBeforeBind(): void {
        $container = new Container();
        $container->extend<ExtendString>(
            ($old, $_container) ==> new ExtendString($old->value.'bar'),
        );
        $container->bind<ExtendString>($_ ==> new ExtendString('foo'));

        self::assertSame('foobar', $container->make<ExtendString>()->value);
    }

    public function testExtendInstanceRebindingCallback(): void {
        $rebound = new Ref(false);
        $container = new Container();
        $container->rebinding<ExtendBox>(($_container, $_box) ==> {
            $rebound->value = true;
        });

        $container->instance<ExtendBox>(new ExtendBox());
        $container->extend<ExtendBox>(($box, $_container) ==> $box);

        self::assertTrue($rebound->value);
    }

    public function testExtendBindRebindingCallback(): void {
        $rebound = new Ref(false);
        $container = new Container();
        $container->rebinding<ExtendBox>(($_container, $_box) ==> {
            $rebound->value = true;
        });
        $container->bind<ExtendBox>($_ ==> new ExtendBox());

        self::assertFalse($rebound->value);

        $container->make<ExtendBox>();
        $container->extend<ExtendBox>(($box, $_container) ==> $box);

        self::assertTrue($rebound->value);
    }

    public function testExtensionWorksOnAliasedBindings(): void {
        $container = new Container();
        $container->singleton<ExtendString>(
            $_ ==> new ExtendString('some value'),
        );
        $container->alias<ExtendString, ExtendStringAlias>();
        $container->extend<ExtendStringAlias>(
            ($value, $_container) ==>
                new ExtendString(($value as ExtendString)->value.' extended'),
        );

        self::assertSame(
            'some value extended',
            $container->make<ExtendString>()->value,
        );
    }

    public function testMultipleExtends(): void {
        $container = new Container();
        $container->bind<ExtendString>($_ ==> new ExtendString('foo'));
        $container->extend<ExtendString>(
            ($old, $_container) ==> new ExtendString($old->value.'bar'),
        );
        $container->extend<ExtendString>(
            ($old, $_container) ==> new ExtendString($old->value.'baz'),
        );

        self::assertSame('foobarbaz', $container->make<ExtendString>()->value);
    }

    public function testUnsetExtend(): void {
        $container = new Container();
        $container->bind<ExtendString>($_ ==> new ExtendString('bar'));
        $container->extend<ExtendString>(
            ($old, $_container) ==> new ExtendString($old->value.'baz'),
        );

        $container->forgetInstance<ExtendString>();
        $container->forgetExtenders<ExtendString>();

        $container->bind<ExtendString>($_ ==> new ExtendString('foo'));

        self::assertSame('foo', $container->make<ExtendString>()->value);
    }

    public function testExtendContextualBinding(): void {
        $container = new Container();
        $container->bind<ExtendConsumer>(
            $c ==> new ExtendConsumer($c->make<ExtendInterface>()),
        );
        $container->when<ExtendConsumer>()
            ->needs<ExtendInterface>()
            ->give($_ ==> new ExtendImplementation('foo'));
        $container->extend<ExtendInterface>(($instance, $_container) ==> {
            self::assertInstanceOf(ExtendImplementation::class, $instance);
            self::assertSame('foo', ($instance as ExtendImplementation)->value);
            return new ExtendImplementation('bar');
        });

        self::assertSame(
            'bar',
            ($container->make<ExtendConsumer>()->stub as ExtendImplementation)
                ->value,
        );
    }

    public function testExtendContextualBindingAfterResolution(): void {
        $container = new Container();
        $container->bind<ExtendConsumer>(
            $c ==> new ExtendConsumer($c->make<ExtendInterface>()),
        );
        $container->when<ExtendConsumer>()
            ->needs<ExtendInterface>()
            ->give($_ ==> new ExtendImplementation('foo'));
        $container->make<ExtendConsumer>();
        $container->extend<ExtendInterface>(($instance, $_container) ==> {
            self::assertInstanceOf(ExtendImplementation::class, $instance);
            self::assertSame('foo', ($instance as ExtendImplementation)->value);
            return new ExtendImplementation('bar');
        });

        self::assertSame(
            'bar',
            ($container->make<ExtendConsumer>()->stub as ExtendImplementation)
                ->value,
        );
    }
}

final class ExtendString implements ExtendStringAlias {
    public function __construct(public string $value) {}
}

/* HAKANA_IGNORE[InterfaceSingleImplementor] A typed key for the ported string key. */
interface ExtendStringAlias {}

final class ExtendBox {
    public string $name = '';
    public int $age = 0;
    public string $foo = '';
    public string $bar = '';
    public string $baz = '';
}

final class ExtendLazyStub {
    public static bool $initialized = false;

    public function init(): void {
        static::$initialized = true;
    }
}

/* HAKANA_IGNORE[InterfaceSingleImplementor] A typed key for the ported string key. */
interface ExtendInterface {}

final class ExtendImplementation implements ExtendInterface {
    public function __construct(public string $value) {}
}

final class ExtendConsumer {
    public function __construct(public ExtendInterface $stub) {}
}

<<__EntryPoint>>
async function laravel_container_extend_test(): Awaitable<void> {
    await (new ContainerExtendTest())->run();
}
