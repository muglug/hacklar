namespace Hacklar\Test\Laravel\Container;

use type HH\Lib\Ref;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\{Container, EntryNotFoundException};
use type Illuminate\Container\Attributes\{Bind, Scoped, Singleton};
use type Illuminate\Contracts\Container\BindingResolutionException;

/**
 * Port of laravel/framework tests/Container/ContainerTest.php.
 *
 * Services are keyed by type, so string keys become small classes and
 * every service has an explicit factory: the container never autowires.
 * Parameter overrides reach a factory through getParameterOverride() and
 * getLastParameterOverride() instead of a second closure argument, and
 * Laravel's positional parameter lists become dicts.
 *
 * Left out:
 * - autowiring and constructor reflection (testResolutionOfDefaultParameters,
 *   testResolutionOfClassWithDefaultParameters,
 *   testResolutionOfClassWithDefaultParametersAndContextualBindings,
 *   testInternalClassWithDefaultParameters,
 *   testCanBuildWithoutParameterStackWithNoConstructors,
 *   testCanBuildWithoutParameterStackWithConstructors,
 *   testWithFactoryHasDependency, testContainerCanCatchCircularDependency,
 *   testAutoConcreteResolution,
 *   testSharedConcreteResolution, testScopedConcreteResolutionResets,
 *   testAbstractToConcreteResolution, testNestedDependencyResolution, the
 *   default-parameter and primitive cases, build(), testWithFactory...,
 *   testResolvingWithArrayOfMixedParameters, testResolvingWithUsingAnInterface,
 *   testContainerCanResolveClasses, testContainerCanBindAnyWord,
 *   testBindingResolutionExceptionMessageWhenClassDoesNotExist,
 *   testCanBuildWithoutParameterStack...);
 * - binding from closure return types (testAbstractCanBeBoundFromConcreteReturnType,
 *   testScopedBindingsWithClosureReturnType, testBindFailsLoudlyWithInvalidArgument);
 * - magic properties (testContainerCanDynamicallySetService) and the
 *   alias case of testBoundInstanceAndAliasCheckViaArrayAccess. Hack has
 *   no ArrayAccess, so testArrayAccess, testBindingsCanBeOverridden and
 *   testUnsetRemoveBoundInstances call the offset methods by class name;
 * - reading the private scopedInstances property
 *   (testScopedDoesNotRegisterDuplicateScopedInstances...);
 * - circular aliases between two types, which the alias<TTarget, TAlias>
 *   constraint cannot express (testItThrowsExceptionOnCircularAliasReference,
 *   testItThrowsExceptionOnIndirectCircularAliasReference);
 * - mocks of make() (testMakeWithMethodIsAnAliasForMakeMethod checks the
 *   overrides reach the factory instead);
 * - call() with method injection (testMethodLevelContextualBinding);
 * - in testCurrentlyResolving, the afterResolvingAttribute() callback on
 *   a constructor parameter, as parameters are not reflected on;
 * - BindWhen, whose closure argument a Hack attribute cannot take
 *   (testBindWhenBindsFirstConditionThatPasses, testBindWhenSingletonAttribute,
 *   testBindWhenThrowsWhenNoConditionPasses,
 *   testBindWhenIsReevaluatedAfterAnInitialMiss,
 *   testBindWhenTakesPrecedenceOverBind, testBindWhenFallsThroughToBind,
 *   testBindAndBindWhenResolveInDeclarationOrder), and
 *   the cases stacking several Bind attributes, which Hack does not repeat
 *   (testChecksForMoreSpecificEnvironmentBeforeFallingBackToDefault,
 *   testFlushResetsEnvironmentResolverAndCheckedBindings).
 */
final class ContainerTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Container::setInstance(null);
    }

    public function testContainerSingleton(): void {
        $container = Container::setInstance(new Container());

        self::assertSame($container, Container::getInstance());

        Container::setInstance(null);

        $container2 = Container::getInstance();

        self::assertInstanceOf(Container::class, $container2);
        self::assertNotSame($container, $container2);
    }

    public function testClosureResolution(): void {
        $container = new Container();
        $container->bind<Name>($_ ==> new Name('Taylor'));
        self::assertSame('Taylor', $container->make<Name>()->value);
    }

    public function testBindIfDoesntRegisterIfServiceAlreadyRegistered(): void {
        $container = new Container();
        $container->bind<Name>($_ ==> new Name('Taylor'));
        $container->bindIf<Name>($_ ==> new Name('Dayle'));

        self::assertSame('Taylor', $container->make<Name>()->value);
    }

    public function testBindIfDoesRegisterIfServiceNotRegisteredYet(): void {
        $container = new Container();
        $container->bind<Surname>($_ ==> new Surname('Taylor'));
        $container->bindIf<Name>($_ ==> new Name('Dayle'));

        self::assertSame('Dayle', $container->make<Name>()->value);
    }

    public function testSingletonIfDoesntRegisterIfBindingAlreadyRegistered(
    ): void {
        $container = new Container();
        $container->singleton<ConcreteStub>($_ ==> new ConcreteStub());
        $firstInstantiation = $container->make<ConcreteStub>();
        $container->singletonIf<ConcreteStub>($_ ==> new ConcreteStub());
        $secondInstantiation = $container->make<ConcreteStub>();
        self::assertSame($firstInstantiation, $secondInstantiation);
    }

    public function testSingletonIfDoesRegisterIfBindingNotRegisteredYet(
    ): void {
        $container = new Container();
        $container->singleton<ConcreteStub>($_ ==> new ConcreteStub());
        $container->singletonIf<OtherStub>($_ ==> new OtherStub());
        $firstInstantiation = $container->make<OtherStub>();
        $secondInstantiation = $container->make<OtherStub>();
        self::assertSame($firstInstantiation, $secondInstantiation);
    }

    public function testSharedClosureResolution(): void {
        $container = new Container();
        $container->singleton<ConcreteStub>($_ ==> new ConcreteStub());
        $firstInstantiation = $container->make<ConcreteStub>();
        $secondInstantiation = $container->make<ConcreteStub>();
        self::assertSame($firstInstantiation, $secondInstantiation);
    }

    public function testScopedClosureResolution(): void {
        $container = new Container();
        $container->scoped<ConcreteStub>($_ ==> new ConcreteStub());
        $firstInstantiation = $container->make<ConcreteStub>();
        $secondInstantiation = $container->make<ConcreteStub>();
        self::assertSame($firstInstantiation, $secondInstantiation);
    }

    public function testScopedIf(): void {
        $container = new Container();
        $container->scopedIf<Name>($_ ==> new Name('foo'));
        self::assertSame('foo', $container->make<Name>()->value);
        $container->scopedIf<Name>($_ ==> new Name('bar'));
        self::assertSame('foo', $container->make<Name>()->value);
        self::assertNotSame('bar', $container->make<Name>()->value);
    }

    public function testScopedClosureResets(): void {
        $container = new Container();
        $container->scoped<ConcreteStub>($_ ==> new ConcreteStub());
        $firstInstantiation = $container->make<ConcreteStub>();

        $container->forgetScopedInstances();

        $secondInstantiation = $container->make<ConcreteStub>();
        self::assertNotSame($firstInstantiation, $secondInstantiation);
    }

    public function testArrayAccess(): void {
        $container = new Container();
        self::assertFalse($container->offsetExists(Name::class));
        $container->offsetSet(Name::class, new Name('foo'));
        self::assertTrue($container->offsetExists(Name::class));
        self::assertSame(
            'foo',
            ($container->offsetGet(Name::class) as Name)->value,
        );
        $container->offsetUnset(Name::class);
        self::assertFalse($container->offsetExists(Name::class));
    }

    public function testBindingsCanBeOverridden(): void {
        $container = new Container();
        $container->offsetSet(Name::class, new Name('bar'));
        $container->offsetSet(Name::class, new Name('baz'));
        self::assertSame(
            'baz',
            ($container->offsetGet(Name::class) as Name)->value,
        );
    }

    public function testUnsetRemoveBoundInstances(): void {
        $container = new Container();
        $container->instance<ConcreteStub>(new ConcreteStub());
        $container->offsetUnset(ConcreteStub::class);
        self::assertFalse($container->bound<ConcreteStub>());
    }

    public function testContainerIsPassedToResolvers(): void {
        $container = new Container();
        $received = new Ref(null);
        $container->bind<ConcreteStub>($c ==> {
            $received->value = $c;
            return new ConcreteStub();
        });
        $container->make<ConcreteStub>();
        self::assertSame($container, $received->value);
    }

    public function testAliases(): void {
        $container = new Container();
        $container->instance<Foo>(new Foo('bar'));
        $container->alias<Foo, Baz>();
        $container->alias<Baz, Bat>();

        self::assertSame('bar', ($container->make<Foo>()->value));
        self::assertSame('bar', ($container->make<Baz>() as Foo)->value);
        self::assertSame('bar', ($container->make<Bat>() as Foo)->value);
    }

    public function testAliasesWithArrayOfParameters(): void {
        $container = new Container();
        $container->bind<Foo>(
            $c ==> new Foo((string)$c->getParameterOverride('config')),
        );
        $container->alias<Foo, Baz>();
        self::assertSame(
            '1,2,3',
            ($container->make<Baz>(dict['config' => '1,2,3']) as Foo)->value,
        );
    }

    public function testBindingAnInstanceAsShared(): void {
        $container = new Container();
        $bound = new ConcreteStub();
        $container->instance<ConcreteStub>($bound);
        $object = $container->make<ConcreteStub>();
        self::assertSame($bound, $object);
    }

    public function testBound(): void {
        $container = new Container();
        $container->bind<ConcreteStub>($_ ==> new ConcreteStub());
        self::assertTrue($container->bound<ConcreteStub>());
        self::assertFalse($container->bound<ContractStub>());

        $container = new Container();
        $container->bind<ContractStub>($_ ==> new ImplementationStub());
        self::assertTrue($container->bound<ContractStub>());
        self::assertFalse($container->bound<ImplementationStub>());
    }

    public function testReboundListeners(): void {
        $rebind = new Ref(false);
        $container = new Container();
        $container->bind<ConcreteStub>($_ ==> new ConcreteStub());
        $container->rebinding<ConcreteStub>(($_container, $_value) ==> {
            $rebind->value = true;
        });
        $container->bind<ConcreteStub>($_ ==> new ConcreteStub());

        self::assertTrue($rebind->value);
    }

    public function testReboundListenersOnInstances(): void {
        $rebind = new Ref(false);
        $container = new Container();
        $container->instance<ConcreteStub>(new ConcreteStub());
        $container->rebinding<ConcreteStub>(($_container, $_value) ==> {
            $rebind->value = true;
        });
        $container->instance<ConcreteStub>(new ConcreteStub());

        self::assertTrue($rebind->value);
    }

    public function testReboundListenersOnInstancesOnlyFiresIfWasAlreadyBound(
    ): void {
        $rebind = new Ref(false);
        $container = new Container();
        $container->rebinding<ConcreteStub>(($_container, $_value) ==> {
            $rebind->value = true;
        });
        $container->instance<ConcreteStub>(new ConcreteStub());

        self::assertFalse($rebind->value);
    }

    public function testBindingResolutionExceptionMessage(): void {
        $container = new Container();
        self::assertThrows(
            BindingResolutionException::class,
            () ==> $container->make<ContractStub>(),
            'Target ['.nameof ContractStub.'] is not instantiable.',
        );
    }

    public function testBindingResolutionExceptionMessageIncludesBuildStack(
    ): void {
        $container = new Container();
        $container->bind<DependentStub>(
            $c ==> new DependentStub($c->make<ContractStub>()),
        );
        self::assertThrows(
            BindingResolutionException::class,
            () ==> $container->make<DependentStub>(),
            'Target ['.
            nameof ContractStub.
            '] is not instantiable while building ['.
            nameof DependentStub.
            '].',
        );
    }

    public function testForgetInstanceForgetsInstance(): void {
        $container = new Container();
        $containerConcreteStub = new ConcreteStub();
        $container->instance<ConcreteStub>($containerConcreteStub);
        self::assertTrue($container->isShared<ConcreteStub>());
        $container->forgetInstance<ConcreteStub>();
        self::assertFalse($container->isShared<ConcreteStub>());
    }

    public function testForgetInstancesForgetsAllInstances(): void {
        $container = new Container();
        $container->instance<ConcreteStub>(new ConcreteStub());
        $container->instance<OtherStub>(new OtherStub());
        $container->instance<Name>(new Name('three'));
        self::assertTrue($container->isShared<ConcreteStub>());
        self::assertTrue($container->isShared<OtherStub>());
        self::assertTrue($container->isShared<Name>());
        $container->forgetInstances();
        self::assertFalse($container->isShared<ConcreteStub>());
        self::assertFalse($container->isShared<OtherStub>());
        self::assertFalse($container->isShared<Name>());
    }

    public function testContainerFlushFlushesAllBindingsAliasesAndResolvedInstances(
    ): void {
        $container = new Container();
        $container->bind<ImplementationStub>(
            $_ ==> new ImplementationStub(),
            true,
        );
        $container->alias<ImplementationStub, ContractStub>();
        $container->make<ImplementationStub>();
        self::assertTrue($container->resolved<ImplementationStub>());
        self::assertTrue($container->isAlias<ContractStub>());
        self::assertArrayHasKey(
            nameof ImplementationStub,
            $container->getBindings(),
        );
        self::assertTrue($container->isShared<ImplementationStub>());
        $container->flush();
        self::assertFalse($container->resolved<ImplementationStub>());
        self::assertFalse($container->isAlias<ContractStub>());
        self::assertEmpty($container->getBindings());
        self::assertFalse($container->isShared<ImplementationStub>());
    }

    public function testResolvedResolvesAliasToBindingNameBeforeChecking(
    ): void {
        $container = new Container();
        $container->bind<ImplementationStub>(
            $_ ==> new ImplementationStub(),
            true,
        );
        $container->alias<ImplementationStub, ContractStub>();

        self::assertFalse($container->resolved<ImplementationStub>());
        self::assertFalse($container->resolved<ContractStub>());

        $container->make<ImplementationStub>();

        self::assertTrue($container->resolved<ImplementationStub>());
        self::assertTrue($container->resolved<ContractStub>());
    }

    public function testGetAlias(): void {
        $container = new Container();
        $container->alias<ImplementationStub, ContractStub>();
        self::assertSame(
            nameof ImplementationStub,
            $container->getAlias<ContractStub>(),
        );
    }

    public function testCurrentlyResolving(): void {
        $container = new Container();
        $container->bind<CurrentResolvingConcrete>(
            $c ==> new CurrentResolvingConcrete($c->currentlyResolving()),
        );
        $resolved = $container->make<CurrentResolvingConcrete>();

        self::assertEquals(
            CurrentResolvingConcrete::class,
            $resolved->currentlyResolving,
        );
        self::assertNull($container->currentlyResolving());
    }

    public function testGetAliasRecursive(): void {
        $container = new Container();
        $container->alias<Foo, Baz>();
        $container->alias<Baz, Bat>();
        self::assertSame(Foo::class, $container->getAlias<Bat>());
        self::assertTrue($container->isAlias<Bat>());
        self::assertTrue($container->isAlias<Baz>());
        self::assertFalse($container->isAlias<Foo>());
    }

    public function testItThrowsExceptionWhenAbstractIsSameAsAlias(): void {
        $container = new Container();
        self::assertThrows(
            \LogicException::class,
            () ==> $container->alias<Name, Name>(),
            '['.nameof Name.'] is aliased to itself.',
        );
    }

    public function testContainerGetFactory(): void {
        $container = new Container();
        $container->bind<Name>($_ ==> new Name('Taylor'));

        $factory = $container->factory<Name>();

        self::assertEquals($container->make<Name>()->value, $factory()->value);
    }

    public function testMakeWithMethodIsAnAliasForMakeMethod(): void {
        $container = new Container();
        $container->bind<Name>(
            $c ==> new Name((string)$c->getParameterOverride('default')),
        );

        $result = $container->makeWith<Name>(dict['default' => 'laurence']);

        self::assertSame('laurence', $result->value);
    }

    public function testResolvingWithArrayOfParameters(): void {
        $container = new Container();
        $container->bind<Name>(
            $c ==> new Name(
                $c->hasParameterOverride('default')
                    ? (string)$c->getParameterOverride('default')
                    : 'taylor',
            ),
        );
        self::assertSame(
            'adam',
            $container->make<Name>(dict['default' => 'adam'])->value,
        );
        self::assertSame('taylor', $container->make<Name>()->value);

        $container->bind<Parameters>(
            $c ==> new Parameters($c->getLastParameterOverride()),
        );
        self::assertEquals(
            dict['0' => 1, '1' => 2, '2' => 3],
            $container->make<Parameters>(dict['0' => 1, '1' => 2, '2' => 3])
                ->values,
        );
    }

    public function testNestedParameterOverride(): void {
        $container = new Container();
        $container->bind<Foo>(
            $c ==> new Foo(
                (
                    $c->make<Parameters>(dict['name' => 'Taylor'])
                        ->values['name'] ??
                    null
                ) as string,
            ),
        );
        $container->bind<Parameters>(
            $c ==> new Parameters($c->getLastParameterOverride()),
        );

        self::assertSame(
            'Taylor',
            $container->make<Foo>(dict['0' => 'something'])->value,
        );
    }

    public function testNestedParametersAreResetForFreshMake(): void {
        $container = new Container();
        $container->bind<Holder>($c ==> new Holder($c->make<Parameters>()));
        $container->bind<Parameters>(
            $c ==> new Parameters($c->getLastParameterOverride()),
        );

        self::assertSame(
            dict[],
            $container->make<Holder>(dict['0' => 'something'])
                ->parameters
                ->values,
        );
    }

    public function testSingletonBindingsNotRespectedWithMakeParameters(
    ): void {
        $container = new Container();
        $container->singleton<Parameters>(
            $c ==> new Parameters($c->getLastParameterOverride()),
        );

        self::assertEquals(
            dict['name' => 'taylor'],
            $container->make<Parameters>(dict['name' => 'taylor'])->values,
        );
        self::assertEquals(
            dict['name' => 'abigail'],
            $container->make<Parameters>(dict['name' => 'abigail'])->values,
        );
    }

    public function testContainerKnowsEntry(): void {
        $container = new Container();
        $container->bind<ContractStub>($_ ==> new ImplementationStub());
        self::assertTrue($container->has<ContractStub>());
    }

    public function testUnknownEntryThrowsException(): void {
        $container = new Container();
        self::assertThrows(
            EntryNotFoundException::class,
            () ==> $container->get<Name>(),
        );
    }

    public function testBoundEntriesThrowsContainerExceptionWhenNotResolvable(
    ): void {
        $container = new Container();
        $container->bind<DependentStub>(
            $c ==> new DependentStub($c->make<ContractStub>()),
        );
        self::assertThrows(
            BindingResolutionException::class,
            () ==> $container->get<DependentStub>(),
        );
    }

    public function testContainerSingletonAttribute(): void {
        $container = new Container();
        $container->bind<SingletonAttributeStub>(
            $_ ==> new SingletonAttributeStub(),
        );
        $firstInstantiation = $container->get<SingletonAttributeStub>();
        $secondInstantiation = $container->get<SingletonAttributeStub>();

        self::assertSame($firstInstantiation, $secondInstantiation);
        self::assertTrue($container->isShared<SingletonAttributeStub>());
    }

    public function testContainerScopedAttribute(): void {
        $container = new Container();
        $container->bind<ScopedAttributeStub>($_ ==> new ScopedAttributeStub());
        $firstInstantiation = $container->get<ScopedAttributeStub>();
        $secondInstantiation = $container->get<ScopedAttributeStub>();

        self::assertSame($firstInstantiation, $secondInstantiation);

        $container->forgetScopedInstances();

        $thirdInstantiation = $container->get<ScopedAttributeStub>();
        self::assertNotSame($firstInstantiation, $thirdInstantiation);
    }

    public function testBindInterfaceToSingleton(): void {
        $container = self::bindContainer();
        $container->resolveEnvironmentUsing($_environments ==> true);

        $firstInstantiation = $container->get<BindSingletonTestInterface>();
        $secondInstantiation = $container->get<BindSingletonTestInterface>();

        self::assertSame($firstInstantiation, $secondInstantiation);
    }

    public function testBindInterfaceToScoped(): void {
        $container = self::bindContainer();
        $container->resolveEnvironmentUsing(
            $environments ==> $environments === vec['test'],
        );

        $firstInstantiation = $container->get<BindScopedTestInterface>();
        $secondInstantiation = $container->get<BindScopedTestInterface>();

        self::assertSame($firstInstantiation, $secondInstantiation);

        // With a different environment
        $container->resolveEnvironmentUsing(
            $environments ==> $environments === vec['test2'],
        );
        $thirdInstantiation = $container->get<BindScopedTestInterface>();
        self::assertSame($firstInstantiation, $thirdInstantiation);

        $container->forgetScopedInstances();

        $thirdInstantiation = $container->get<BindScopedTestInterface>();
        self::assertNotSame($firstInstantiation, $thirdInstantiation);
    }

    public function testWildcardBindingButNoEnvironmentResolveSetThrowsBindingResolutionException(
    ): void {
        $container = self::bindContainer();
        self::assertThrows(
            BindingResolutionException::class,
            () ==> $container->make<WildcardOnlyInterface>(),
        );
    }

    public function testBindAttributeIsRecheckedAfterEnvironmentResolverIsSet(
    ): void {
        $container = self::bindContainer();
        self::assertThrows(
            BindingResolutionException::class,
            () ==> $container->make<WildcardOnlyInterface>(),
        );

        $container->resolveEnvironmentUsing($_environments ==> true);

        self::assertInstanceOf(
            WildcardConcrete::class,
            $container->make<WildcardOnlyInterface>(),
        );
    }

    public function testCanPassAStringForEnvironmentEnvironment(): void {
        $container = self::bindContainer();
        $container->resolveEnvironmentUsing(
            $environments ==> \HH\Lib\C\contains($environments, 'cli'),
        );

        self::assertInstanceOf(
            CliConcrete::class,
            $container->make<CliOnlyInterface>(),
        );
    }

    public function testAnEmptyEnvironmentListThrowsAnException(): void {
        $container = self::bindContainer();
        $container->resolveEnvironmentUsing($_environments ==> true);
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $container->make<EmptyEnvInterface>(),
        );
    }

    public function testContainerBindingsTakePrecedence(): void {
        $container = self::bindContainer();
        $container->bind<OverrideInterface>($_ ==> new AltConcrete());

        self::assertInstanceOf(
            AltConcrete::class,
            $container->make<OverrideInterface>(),
        );
    }

    public function testNoMatchingEnvironmentAndNoWildcardThrowsBindingResolutionException(
    ): void {
        $container = self::bindContainer();
        $container->resolveEnvironmentUsing($_environments ==> false);
        self::assertThrows(
            BindingResolutionException::class,
            () ==> $container->make<ProdEnvOnlyInterface>(),
        );
    }

    public function testScopedSingletonWithBind(): void {
        $container = self::bindContainer();
        $container->resolveEnvironmentUsing($_environments ==> true);

        $original = $container->make<IsScoped>();
        $new = $container->make<IsScoped>();

        self::assertSame($original, $new);
        $container->forgetScopedInstances();
        self::assertNotSame($original, $container->make<IsScoped>());
    }

    public function testSingletonWithBind(): void {
        $container = self::bindContainer();
        $container->resolveEnvironmentUsing($_environments ==> true);

        $original = $container->make<IsSingleton>();
        $new = $container->make<IsSingleton>();

        self::assertSame($original, $new);
    }

    public function testCallPassesTheContainer(): void {
        $container = new Container();
        $container->bind<Name>($_ ==> new Name('Taylor'));

        self::assertSame(
            'Taylor',
            $container->call($c ==> $c->make<Name>()->value),
        );
        self::assertSame(
            'Taylor',
            $container->wrap($c ==> $c->make<Name>()->value)(),
        );
    }

    // The concrete classes Bind names, each with a factory.
    private static function bindContainer(): Container {
        $container = new Container();
        $container->bind<BindSingletonConcrete>(
            $_ ==> new BindSingletonConcrete(),
        );
        $container->bind<BindScopedConcrete>($_ ==> new BindScopedConcrete());
        $container->bind<WildcardConcrete>($_ ==> new WildcardConcrete());
        $container->bind<CliConcrete>($_ ==> new CliConcrete());
        $container->bind<ProdConcrete>($_ ==> new ProdConcrete());
        $container->bind<OverrideConcrete>($_ ==> new OverrideConcrete());
        $container->bind<IsScopedConcrete>($_ ==> new IsScopedConcrete());
        $container->bind<IsSingletonConcrete>($_ ==> new IsSingletonConcrete());
        return $container;
    }

    public function testBindingAnInstanceReturnsTheInstance(): void {
        $container = new Container();
        $bound = new ConcreteStub();
        $resolved = $container->instance<ConcreteStub>($bound);
        self::assertSame($bound, $resolved);
    }

    // The private scopedInstances list is not read; forgetting scoped
    // instances still gives a fresh one after the rebinding.
    public function testScopedIfDoesNotRegisterDuplicateScopedInstancesWhenRebound(
    ): void {
        $container = new Container();
        $container->scopedIf<ConcreteStub>($_ ==> new ConcreteStub());
        $container->offsetUnset(ConcreteStub::class);
        $container->scopedIf<ConcreteStub>($_ ==> new ConcreteStub());
        $container->forgetScopedInstances();
        $first = $container->make<ConcreteStub>();
        self::assertSame($first, $container->make<ConcreteStub>());
        $container->forgetScopedInstances();
        self::assertNotSame($first, $container->make<ConcreteStub>());
    }
}

final class Name {
    public function __construct(public string $value) {}
}

final class Surname {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Mirrors the bound value. */
        public string $value,
    ) {}
}

/* HAKANA_IGNORE[InterfaceSingleImplementor] A typed key for the ported string key. */
interface Bat {}

/* HAKANA_IGNORE[InterfaceSingleImplementor] A typed key for the ported string key. */
interface Baz extends Bat {}

final class Foo implements Baz {
    public function __construct(public string $value) {}
}

final class Parameters {
    public function __construct(public dict<string, mixed> $values) {}
}

final class Holder {
    public function __construct(public Parameters $parameters) {}
}

/* HAKANA_IGNORE[InterfaceSingleImplementor] A typed key for the ported string key. */
interface ContractStub {}

final class ImplementationStub implements ContractStub {}

final class ConcreteStub {}

final class OtherStub {}

final class DependentStub {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Mirrors Laravel's stub. */
        public ContractStub $impl,
    ) {}
}

final class CurrentResolvingConcrete {
    public function __construct(public ?string $currentlyResolving) {}
}

<<Singleton>>
final class SingletonAttributeStub {}

<<Scoped>>
final class ScopedAttributeStub {}

<<Bind(BindSingletonConcrete::class), Singleton>>
/* HAKANA_IGNORE[InterfaceSingleImplementor] A typed key for the ported string key. */
interface BindSingletonTestInterface {}

final class BindSingletonConcrete implements BindSingletonTestInterface {}

<<Bind(BindScopedConcrete::class, vec['test']), Scoped>>
/* HAKANA_IGNORE[InterfaceSingleImplementor] A typed key for the ported string key. */
interface BindScopedTestInterface {}

final class BindScopedConcrete implements BindScopedTestInterface {}

<<Bind(WildcardConcrete::class)>>
/* HAKANA_IGNORE[InterfaceSingleImplementor] A typed key for the ported string key. */
interface WildcardOnlyInterface {}

final class WildcardConcrete implements WildcardOnlyInterface {}

<<Bind(CliConcrete::class, vec['cli'])>>
/* HAKANA_IGNORE[InterfaceSingleImplementor] A typed key for the ported string key. */
interface CliOnlyInterface {}

final class CliConcrete implements CliOnlyInterface {}

<<Bind(ProdConcrete::class, vec['prod'])>>
/* HAKANA_IGNORE[InterfaceSingleImplementor] A typed key for the ported string key. */
interface ProdEnvOnlyInterface {}

final class ProdConcrete implements ProdEnvOnlyInterface {}

<<Bind(ProdConcrete::class, vec[])>>
interface EmptyEnvInterface {}

<<Bind(OverrideConcrete::class)>>
interface OverrideInterface {}

final class OverrideConcrete implements OverrideInterface {}

final class AltConcrete implements OverrideInterface {}

<<Bind(IsScopedConcrete::class), Scoped>>
/* HAKANA_IGNORE[InterfaceSingleImplementor] A typed key for the ported string key. */
interface IsScoped {}

final class IsScopedConcrete implements IsScoped {}

<<Bind(IsSingletonConcrete::class), Singleton>>
/* HAKANA_IGNORE[InterfaceSingleImplementor] A typed key for the ported string key. */
interface IsSingleton {}

final class IsSingletonConcrete implements IsSingleton {}

<<__EntryPoint>>
async function laravel_container_container_test(): Awaitable<void> {
    await (new ContainerTest())->run();
}
