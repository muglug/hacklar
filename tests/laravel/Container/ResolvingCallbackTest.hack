namespace Hacklar\Test\Laravel\Container;

use type HH\Lib\Ref;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;

/**
 * Port of laravel/framework tests/Container/ResolvingCallbackTest.php.
 *
 * Services are keyed by type and built by explicit factories, so
 * bind(Contract, Implementation::class) becomes a factory for each of the
 * two types, string keys become ResolvingBox, and the global form of
 * resolving()/afterResolving()/beforeResolving() is resolvingAny(),
 * afterResolvingAny() and beforeResolvingAny(). PHP's by-reference
 * counters become Refs.
 *
 * Left out: testResolvingCallbacksShouldBeFiredWhenCalledWithAliases and
 * the string-abstraction cases, whose string keys alias a class that is
 * not a supertype here (testResolvingCallbacksAreCalledOnceForStringAbstractions,
 * testResolvingCallbacksForConcretesAreCalledOnceForStringAbstractions,
 * testResolvingCallbacksAreCalledForConcretesWhenAttachedOnConcretes).
 */
final class ResolvingCallbackTest extends TestCase {
    public function testResolvingCallbacksAreCalledForSpecificAbstracts(
    ): void {
        $container = new Container();
        $container->resolving<ResolvingBox>(($object, $_container) ==> {
            $object->name = 'taylor';
        });
        $container->bind<ResolvingBox>($_ ==> new ResolvingBox());
        $instance = $container->make<ResolvingBox>();

        self::assertSame('taylor', $instance->name);
    }

    public function testResolvingCallbacksAreCalled(): void {
        $container = new Container();
        $container->resolvingAny(($object, $_container) ==> {
            ($object as ResolvingBox)->name = 'taylor';
        });
        $container->bind<ResolvingBox>($_ ==> new ResolvingBox());
        $instance = $container->make<ResolvingBox>();

        self::assertSame('taylor', $instance->name);
    }

    public function testResolvingCallbacksAreCalledForType(): void {
        $container = new Container();
        $container->resolving<ResolvingBox>(($object, $_container) ==> {
            $object->name = 'taylor';
        });
        $container->bind<ResolvingBoxAlias>($_ ==> new ResolvingBox());
        $instance = $container->make<ResolvingBoxAlias>() as ResolvingBox;

        self::assertSame('taylor', $instance->name);
    }

    public function testResolvingCallbacksAreCalledOnceForImplementation(
    ): void {
        $container = self::container();
        $callCounter = new Ref(0);
        $container->resolving<ResolvingContractStub>((
            $_object,
            $_container,
        ) ==> {
            $callCounter->value++;
        });

        $container->make<ResolvingImplementationStub>();
        self::assertEquals(1, $callCounter->value);

        $container->make<ResolvingImplementationStub>();
        self::assertEquals(2, $callCounter->value);
    }

    public function testGlobalResolvingCallbacksAreCalledOnceForImplementation(
    ): void {
        $container = self::container();
        $callCounter = new Ref(0);
        $container->resolvingAny(($_object, $_container) ==> {
            $callCounter->value++;
        });

        $container->make<ResolvingImplementationStub>();
        self::assertEquals(1, $callCounter->value);

        $container->make<ResolvingContractStub>();
        self::assertEquals(2, $callCounter->value);
    }

    public function testResolvingCallbacksAreCalledOnceForSingletonConcretes(
    ): void {
        $container = self::container();
        $callCounter = new Ref(0);
        $container->resolving<ResolvingContractStub>((
            $_object,
            $_container,
        ) ==> {
            $callCounter->value++;
        });

        $container->make<ResolvingImplementationStub>();
        self::assertEquals(1, $callCounter->value);

        $container->make<ResolvingImplementationStub>();
        self::assertEquals(2, $callCounter->value);

        $container->make<ResolvingContractStub>();
        self::assertEquals(3, $callCounter->value);
    }

    public function testResolvingCallbacksCanStillBeAddedAfterTheFirstResolution(
    ): void {
        $container = self::container();
        $container->make<ResolvingImplementationStub>();

        $callCounter = new Ref(0);
        $container->resolving<ResolvingContractStub>((
            $_object,
            $_container,
        ) ==> {
            $callCounter->value++;
        });

        $container->make<ResolvingImplementationStub>();
        self::assertEquals(1, $callCounter->value);
    }

    public function testResolvingCallbacksAreCanceledWhenInterfaceGetsBoundToSomeOtherConcrete(
    ): void {
        $container = self::container();
        $callCounter = new Ref(0);
        $container->resolving<ResolvingImplementationStub>(
            ($_object, $_container) ==> {
                $callCounter->value++;
            },
        );

        $container->make<ResolvingContractStub>();
        self::assertEquals(1, $callCounter->value);

        $container->bind<ResolvingContractStub>(
            $_ ==> new ResolvingImplementationStubTwo(),
        );
        $container->make<ResolvingContractStub>();
        self::assertEquals(1, $callCounter->value);
    }

    public function testResolvingCallbacksAreCalledOnceForImplementation2(
    ): void {
        $container = self::container();
        $callCounter = new Ref(0);
        $container->resolving<ResolvingContractStub>((
            $_object,
            $_container,
        ) ==> {
            $callCounter->value++;
        });

        $container->make<ResolvingContractStub>();
        self::assertEquals(1, $callCounter->value);

        $container->make<ResolvingImplementationStub>();
        self::assertEquals(2, $callCounter->value);

        $container->make<ResolvingImplementationStub>();
        self::assertEquals(3, $callCounter->value);

        $container->make<ResolvingContractStub>();
        self::assertEquals(4, $callCounter->value);
    }

    public function testRebindingDoesNotAffectResolvingCallbacks(): void {
        $container = self::container();
        $callCounter = new Ref(0);
        $container->resolving<ResolvingContractStub>((
            $_object,
            $_container,
        ) ==> {
            $callCounter->value++;
        });
        $container->bind<ResolvingContractStub>(
            $_ ==> new ResolvingImplementationStub(),
        );

        $container->make<ResolvingContractStub>();
        self::assertEquals(1, $callCounter->value);

        $container->make<ResolvingImplementationStub>();
        self::assertEquals(2, $callCounter->value);

        $container->make<ResolvingImplementationStub>();
        self::assertEquals(3, $callCounter->value);

        $container->make<ResolvingContractStub>();
        self::assertEquals(4, $callCounter->value);
    }

    public function testParametersPassedIntoResolvingCallbacks(): void {
        $container = new Container();
        $calls = new Ref(0);
        $container->resolving<ResolvingContractStub>(($obj, $app) ==> {
            self::assertInstanceOf(ResolvingContractStub::class, $obj);
            self::assertInstanceOf(ResolvingImplementationStubTwo::class, $obj);
            self::assertSame($container, $app);
            $calls->value++;
        });

        $container->afterResolving<ResolvingContractStub>(($obj, $app) ==> {
            self::assertInstanceOf(ResolvingContractStub::class, $obj);
            self::assertInstanceOf(ResolvingImplementationStubTwo::class, $obj);
            self::assertSame($container, $app);
            $calls->value++;
        });

        $container->afterResolvingAny(($obj, $app) ==> {
            self::assertInstanceOf(ResolvingContractStub::class, $obj);
            self::assertInstanceOf(ResolvingImplementationStubTwo::class, $obj);
            self::assertSame($container, $app);
            $calls->value++;
        });

        $container->bind<ResolvingContractStub>(
            $_ ==> new ResolvingImplementationStubTwo(),
        );
        $container->make<ResolvingContractStub>();
        self::assertSame(3, $calls->value);
    }

    public function testResolvingCallbacksAreCallWhenRebindHappens(): void {
        $container = self::container(false);

        $resolvingCallCounter = new Ref(0);
        $container->resolving<ResolvingContractStub>((
            $_object,
            $_container,
        ) ==> {
            $resolvingCallCounter->value++;
        });

        $rebindCallCounter = new Ref(0);
        $container->rebinding<ResolvingContractStub>((
            $_container,
            $_object,
        ) ==> {
            $rebindCallCounter->value++;
        });

        $container->bind<ResolvingContractStub>(
            $_ ==> new ResolvingImplementationStub(),
        );
        $container->make<ResolvingContractStub>();
        self::assertEquals(1, $resolvingCallCounter->value);
        self::assertEquals(0, $rebindCallCounter->value);

        $container->bind<ResolvingContractStub>(
            $_ ==> new ResolvingImplementationStubTwo(),
        );
        self::assertEquals(2, $resolvingCallCounter->value);
        self::assertEquals(1, $rebindCallCounter->value);

        $container->make<ResolvingImplementationStubTwo>();
        self::assertEquals(3, $resolvingCallCounter->value);
        self::assertEquals(1, $rebindCallCounter->value);

        $container->bind<ResolvingContractStub>(
            $_ ==> new ResolvingImplementationStubTwo(),
        );
        self::assertEquals(4, $resolvingCallCounter->value);
        self::assertEquals(2, $rebindCallCounter->value);

        $container->make<ResolvingContractStub>();
        self::assertEquals(5, $resolvingCallCounter->value);
        self::assertEquals(2, $rebindCallCounter->value);
    }

    public function testResolvingCallbacksArentCalledWhenNoRebindingsAreRegistered(
    ): void {
        $container = self::container();
        $callCounter = new Ref(0);
        $container->resolving<ResolvingContractStub>((
            $_object,
            $_container,
        ) ==> {
            $callCounter->value++;
        });

        $container->make<ResolvingContractStub>();
        self::assertEquals(1, $callCounter->value);

        $container->bind<ResolvingContractStub>(
            $_ ==> new ResolvingImplementationStubTwo(),
        );
        self::assertEquals(1, $callCounter->value);

        $container->make<ResolvingImplementationStubTwo>();
        self::assertEquals(2, $callCounter->value);

        $container->bind<ResolvingContractStub>(
            $_ ==> new ResolvingImplementationStubTwo(),
        );
        self::assertEquals(2, $callCounter->value);

        $container->make<ResolvingContractStub>();
        self::assertEquals(3, $callCounter->value);
    }

    public function testRebindingDoesNotAffectMultipleResolvingCallbacks(
    ): void {
        $container = self::container();
        $callCounter = new Ref(0);
        $container->resolving<ResolvingContractStub>((
            $_object,
            $_container,
        ) ==> {
            $callCounter->value++;
        });
        $container->resolving<ResolvingImplementationStubTwo>(
            ($_object, $_container) ==> {
                $callCounter->value++;
            },
        );

        // it should call the callback for interface
        $container->make<ResolvingContractStub>();
        self::assertEquals(1, $callCounter->value);

        // it should call the callback for interface
        $container->make<ResolvingImplementationStub>();
        self::assertEquals(2, $callCounter->value);

        // should call the callback for the interface it implements
        // plus the callback for ResolvingImplementationStubTwo.
        $container->make<ResolvingImplementationStubTwo>();
        self::assertEquals(4, $callCounter->value);
    }

    public function testResolvingCallbacksAreCalledForInterfaces(): void {
        $container = self::container();
        $callCounter = new Ref(0);
        $container->resolving<ResolvingContractStub>((
            $_object,
            $_container,
        ) ==> {
            $callCounter->value++;
        });

        $container->make<ResolvingContractStub>();
        self::assertEquals(1, $callCounter->value);
    }

    public function testResolvingCallbacksAreCalledForConcretesWhenAttachedOnInterface(
    ): void {
        $container = self::container();
        $callCounter = new Ref(0);
        $container->resolving<ResolvingImplementationStub>(
            ($_object, $_container) ==> {
                $callCounter->value++;
            },
        );

        $container->make<ResolvingContractStub>();
        self::assertEquals(1, $callCounter->value);

        $container->make<ResolvingImplementationStub>();
        self::assertEquals(2, $callCounter->value);
    }

    public function testResolvingCallbacksAreCalledForConcretesWithNoBinding(
    ): void {
        $container = new Container();
        $container->bind<ResolvingImplementationStub>(
            $_ ==> new ResolvingImplementationStub(),
        );
        $callCounter = new Ref(0);
        $container->resolving<ResolvingImplementationStub>(
            ($_object, $_container) ==> {
                $callCounter->value++;
            },
        );

        $container->make<ResolvingImplementationStub>();
        self::assertEquals(1, $callCounter->value);
        $container->make<ResolvingImplementationStub>();
        self::assertEquals(2, $callCounter->value);
    }

    public function testResolvingCallbacksAreCalledForInterFacesWithNoBinding(
    ): void {
        $container = new Container();
        $container->bind<ResolvingImplementationStub>(
            $_ ==> new ResolvingImplementationStub(),
        );
        $callCounter = new Ref(0);
        $container->resolving<ResolvingContractStub>((
            $_object,
            $_container,
        ) ==> {
            $callCounter->value++;
        });

        $container->make<ResolvingImplementationStub>();
        self::assertEquals(1, $callCounter->value);
        $container->make<ResolvingImplementationStub>();
        self::assertEquals(2, $callCounter->value);
    }

    public function testAfterResolvingCallbacksAreCalledOnceForImplementation(
    ): void {
        $container = self::container();
        $callCounter = new Ref(0);
        $container->afterResolving<ResolvingContractStub>(
            ($_object, $_container) ==> {
                $callCounter->value++;
            },
        );

        $container->make<ResolvingImplementationStub>();
        self::assertEquals(1, $callCounter->value);

        $container->make<ResolvingContractStub>();
        self::assertEquals(2, $callCounter->value);
    }

    public function testBeforeResolvingCallbacksAreCalled(): void {
        // Given a call counter initialized to zero.
        $container = self::container();
        $callCounter = new Ref(0);

        // When we add a before resolving callback that increment the counter by one.
        $container->beforeResolving<ResolvingContractStub>(
            ($_type, $_container) ==> {
                $callCounter->value++;
            },
        );

        // Then resolving the implementation stub increases the counter by one.
        $container->make<ResolvingImplementationStub>();
        self::assertEquals(1, $callCounter->value);

        // And resolving the contract stub increases the counter by one.
        $container->make<ResolvingContractStub>();
        self::assertEquals(2, $callCounter->value);
    }

    public function testGlobalBeforeResolvingCallbacksAreCalled(): void {
        // Given a call counter initialized to zero.
        $container = self::container();
        $callCounter = new Ref(0);

        // When we add a global before resolving callback that increment that counter by one.
        $container->beforeResolvingAny(($_type, $_container) ==> {
            $callCounter->value++;
        });

        // Then resolving anything increases the counter by one.
        $container->make<ResolvingImplementationStub>();
        self::assertEquals(1, $callCounter->value);
    }

    // Laravel's bind(Contract, Implementation::class), plus the factories
    // autowiring would stand in for.
    private static function container(bool $bindContract = true): Container {
        $container = new Container();
        if ($bindContract) {
            $container->bind<ResolvingContractStub>(
                $_ ==> new ResolvingImplementationStub(),
            );
        }
        $container->bind<ResolvingImplementationStub>(
            $_ ==> new ResolvingImplementationStub(),
        );
        $container->bind<ResolvingImplementationStubTwo>(
            $_ ==> new ResolvingImplementationStubTwo(),
        );
        return $container;
    }
}

/* HAKANA_IGNORE[InterfaceSingleImplementor] A typed key for the ported string key. */
interface ResolvingBoxAlias {}

final class ResolvingBox implements ResolvingBoxAlias {
    public string $name = '';
}

interface ResolvingContractStub {}

final class ResolvingImplementationStub implements ResolvingContractStub {}

final class ResolvingImplementationStubTwo implements ResolvingContractStub {}

<<__EntryPoint>>
async function laravel_container_resolving_callback_test(): Awaitable<void> {
    await (new ResolvingCallbackTest())->run();
}
