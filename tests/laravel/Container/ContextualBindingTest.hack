namespace Hacklar\Test\Laravel\Container;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;

/**
 * Port of laravel/framework tests/Container/ContextualBindingTest.php.
 *
 * Consumers are built by explicit factories (the container does not
 * autowire), so each consumer is bound to a factory that makes its
 * dependency, and give(Class::class) becomes giveService<Class>(). The
 * string key 'stub' becomes the concrete class, aliased to the contract.
 * when() takes one consumer type, so the multiple-class case calls it once
 * per consumer.
 *
 * Left out: primitive and variadic parameters, giveTagged() and
 * giveConfig() (testContainerCanInjectSimpleVariable through
 * testContextualBindingGivesValuesFromConfigArray), contextual bindings
 * on string aliases (testContextualBindingDoesNotFollowStaleAliases),
 * nested optional dependencies, and method injection through call()
 * (testContextualBindingWorksForMethodInvocation). By name:
 * - aliased string targets: testContextualBindingWorksWithAliasedTargets;
 * - optional constructor parameters:
 *   testContextualBindingWorksForNestedOptionalDependencies;
 * - variadic parameters: testContextualBindingWorksForVariadicDependencies,
 *   testContextualBindingWorksForVariadicDependenciesWithNothingBound,
 *   testContextualBindingWorksForVariadicAfterNonVariadicDependencies,
 *   testContextualBindingWorksForVariadicAfterNonVariadicDependenciesWithNothingBound,
 *   testContextualBindingWorksForVariadicDependenciesWithoutFactory;
 * - giveTagged(): testContextualBindingGivesTagsForArrayWithNoTagsDefined,
 *   testContextualBindingGivesTagsForVariadicWithNoTagsDefined,
 *   testContextualBindingGivesTagsForArray,
 *   testContextualBindingGivesTagsForVariadic;
 * - giveConfig(): testContextualBindingGivesValuesFromConfigOptionalValueNull,
 *   testContextualBindingGivesValuesFromConfigOptionalValueSet,
 *   testContextualBindingGivesValuesFromConfigWithDefault.
 */
final class ContextualBindingTest extends TestCase {
    public function testContainerCanInjectDifferentImplementationsDependingOnContext(
    ): void {
        $container = self::container();
        $container->bind<ContextContractStub>(
            $_ ==> new ContextImplementationStub(),
        );

        $container->when<ContextInjectOne>()
            ->needs<ContextContractStub>()
            ->giveService<ContextImplementationStub>();
        $container->when<ContextInjectTwo>()
            ->needs<ContextContractStub>()
            ->giveService<ContextImplementationStubTwo>();

        $one = $container->make<ContextInjectOne>();
        $two = $container->make<ContextInjectTwo>();

        self::assertInstanceOf(ContextImplementationStub::class, $one->impl);
        self::assertInstanceOf(ContextImplementationStubTwo::class, $two->impl);

        // Test With Closures
        $container = self::container();
        $container->bind<ContextContractStub>(
            $_ ==> new ContextImplementationStub(),
        );

        $container->when<ContextInjectOne>()
            ->needs<ContextContractStub>()
            ->giveService<ContextImplementationStub>();
        $container->when<ContextInjectTwo>()
            ->needs<ContextContractStub>()
            ->give(
                $container ==> $container->make<ContextImplementationStubTwo>(),
            );

        $one = $container->make<ContextInjectOne>();
        $two = $container->make<ContextInjectTwo>();

        self::assertInstanceOf(ContextImplementationStub::class, $one->impl);
        self::assertInstanceOf(ContextImplementationStubTwo::class, $two->impl);

        // Test nesting to make the same 'abstract' in different context
        $container = self::container();
        $container->bind<ContextContractStub>(
            $_ ==> new ContextImplementationStub(),
        );

        $container->when<ContextInjectOne>()
            ->needs<ContextContractStub>()
            ->give($container ==> $container->make<ContextContractStub>());

        $one = $container->make<ContextInjectOne>();

        self::assertInstanceOf(ContextImplementationStub::class, $one->impl);
    }

    public function testContextualBindingWorksForExistingInstancedBindings(
    ): void {
        $container = self::container();

        $container->instance<ContextContractStub>(
            new ContextImplementationStub(),
        );

        $container->when<ContextInjectOne>()
            ->needs<ContextContractStub>()
            ->giveService<ContextImplementationStubTwo>();

        self::assertInstanceOf(
            ContextImplementationStubTwo::class,
            $container->make<ContextInjectOne>()->impl,
        );
    }

    public function testContextualBindingWorksForNewlyInstancedBindings(
    ): void {
        $container = self::container();

        $container->when<ContextInjectOne>()
            ->needs<ContextContractStub>()
            ->giveService<ContextImplementationStubTwo>();

        $container->instance<ContextContractStub>(
            new ContextImplementationStub(),
        );

        self::assertInstanceOf(
            ContextImplementationStubTwo::class,
            $container->make<ContextInjectOne>()->impl,
        );
    }

    public function testContextualBindingWorksOnExistingAliasedInstances(
    ): void {
        $container = self::container();

        $container->instance<ContextImplementationStub>(
            new ContextImplementationStub(),
        );
        $container->alias<ContextImplementationStub, ContextContractStub>();

        $container->when<ContextInjectOne>()
            ->needs<ContextContractStub>()
            ->giveService<ContextImplementationStubTwo>();

        self::assertInstanceOf(
            ContextImplementationStubTwo::class,
            $container->make<ContextInjectOne>()->impl,
        );
    }

    public function testContextualBindingWorksOnNewAliasedInstances(): void {
        $container = self::container();

        $container->when<ContextInjectOne>()
            ->needs<ContextContractStub>()
            ->giveService<ContextImplementationStubTwo>();

        $container->instance<ContextImplementationStub>(
            new ContextImplementationStub(),
        );
        $container->alias<ContextImplementationStub, ContextContractStub>();

        self::assertInstanceOf(
            ContextImplementationStubTwo::class,
            $container->make<ContextInjectOne>()->impl,
        );
    }

    public function testContextualBindingWorksOnNewAliasedBindings(): void {
        $container = self::container();

        $container->when<ContextInjectOne>()
            ->needs<ContextContractStub>()
            ->giveService<ContextImplementationStubTwo>();

        $container->alias<ContextImplementationStub, ContextContractStub>();

        self::assertInstanceOf(
            ContextImplementationStubTwo::class,
            $container->make<ContextInjectOne>()->impl,
        );
    }

    public function testContextualBindingWorksForMultipleClasses(): void {
        $container = self::container();
        $container->bind<ContextContractStub>(
            $_ ==> new ContextImplementationStub(),
        );

        $container->when<ContextInjectTwo>()
            ->needs<ContextContractStub>()
            ->giveService<ContextImplementationStubTwo>();
        $container->when<ContextInjectThree>()
            ->needs<ContextContractStub>()
            ->giveService<ContextImplementationStubTwo>();

        self::assertInstanceOf(
            ContextImplementationStub::class,
            $container->make<ContextInjectOne>()->impl,
        );

        self::assertInstanceOf(
            ContextImplementationStubTwo::class,
            $container->make<ContextInjectTwo>()->impl,
        );

        self::assertInstanceOf(
            ContextImplementationStubTwo::class,
            $container->make<ContextInjectThree>()->impl,
        );
    }

    public function testContextualBindingDoesntOverrideNonContextualResolution(
    ): void {
        $container = self::container();

        $container->instance<ContextImplementationStub>(
            new ContextImplementationStub(),
        );
        $container->alias<ContextImplementationStub, ContextContractStub>();

        $container->when<ContextInjectTwo>()
            ->needs<ContextContractStub>()
            ->giveService<ContextImplementationStubTwo>();

        self::assertInstanceOf(
            ContextImplementationStubTwo::class,
            $container->make<ContextInjectTwo>()->impl,
        );

        self::assertInstanceOf(
            ContextImplementationStub::class,
            $container->make<ContextInjectOne>()->impl,
        );
    }

    public function testContextuallyBoundInstancesAreNotUnnecessarilyRecreated(
    ): void {
        ContextInjectInstantiations::$instantiations = 0;

        $container = self::container();

        $container->instance<ContextContractStub>(
            new ContextImplementationStub(),
        );
        $container->instance<ContextInjectInstantiations>(
            new ContextInjectInstantiations(),
        );

        self::assertEquals(1, ContextInjectInstantiations::$instantiations);

        $container->when<ContextInjectOne>()
            ->needs<ContextContractStub>()
            ->giveService<ContextInjectInstantiations>();

        $container->make<ContextInjectOne>();
        $container->make<ContextInjectOne>();
        $container->make<ContextInjectOne>();
        $container->make<ContextInjectOne>();

        self::assertEquals(1, ContextInjectInstantiations::$instantiations);
    }

    // The factories autowiring would stand in for.
    private static function container(): Container {
        $container = new Container();
        $container->bind<ContextImplementationStub>(
            $_ ==> new ContextImplementationStub(),
        );
        $container->bind<ContextImplementationStubTwo>(
            $_ ==> new ContextImplementationStubTwo(),
        );
        $container->bind<ContextInjectOne>(
            $c ==> new ContextInjectOne($c->make<ContextContractStub>()),
        );
        $container->bind<ContextInjectTwo>(
            $c ==> new ContextInjectTwo($c->make<ContextContractStub>()),
        );
        $container->bind<ContextInjectThree>(
            $c ==> new ContextInjectThree($c->make<ContextContractStub>()),
        );
        return $container;
    }
}

interface ContextContractStub {}

final class ContextImplementationStub implements ContextContractStub {}

final class ContextImplementationStubTwo implements ContextContractStub {}

final class ContextInjectInstantiations implements ContextContractStub {
    public static int $instantiations = 0;

    public function __construct() {
        static::$instantiations++;
    }
}

final class ContextInjectOne {
    public function __construct(public ContextContractStub $impl) {}
}

final class ContextInjectTwo {
    public function __construct(public ContextContractStub $impl) {}
}

final class ContextInjectThree {
    public function __construct(public ContextContractStub $impl) {}
}

<<__EntryPoint>>
async function laravel_container_contextual_binding_test(): Awaitable<void> {
    await (new ContextualBindingTest())->run();
}
