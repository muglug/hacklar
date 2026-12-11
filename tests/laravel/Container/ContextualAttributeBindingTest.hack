namespace Hacklar\Test\Laravel\Container;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Config\Repository;
use type Illuminate\Container\Container;
use type Illuminate\Container\Attributes\{Config, Context, Give, Tag};
use type Illuminate\Contracts\Config\Repository as ConfigRepository;
use type Illuminate\Contracts\Container\ContextualAttribute;
use type Illuminate\Log\Context\Repository as ContextRepository;

/**
 * Port of laravel/framework tests/Container/ContextualAttributeBindingTest.php.
 *
 * The container does not reflect on constructor parameters, so each
 * consumer's factory names the attribute and passes it to
 * resolveFromAttribute(), which honours whenHasAttribute() handlers just
 * as Laravel's resolution does. Services are keyed by type ('config'
 * becomes the config repository contract).
 *
 * testAuthAttribute calls the attribute's typed resolve(), since
 * resolveFromAttribute() returns mixed, and binds a recording auth factory through the Auth
 * facade's AuthBinding instead of a PHPUnit double of the AuthManager,
 * and takes string guard names (no UnitEnum names).
 *
 * Left out: the attributes not ported (Authenticated, CurrentUser,
 * RequestAttribute), cases built on PHPUnit doubles of the managers
 * (testCacheAttribute, testDatabaseAttribute, testLogAttribute,
 * testStorageAttribute, testRouteParameterAttribute...,
 * testContextAttributeInteractingWithHidden), attributes with after
 * callbacks, and the cases that resolve attributes on call() parameters.
 * By name: testAuthedAttribute (attribute not ported);
 * testRouteParameterAttributeWithouthParameterName (a manager double);
 * testDependencyWithAfterCallbackAttributeCanBeResolved (after callbacks
 * on reflected parameters); testInjectionWithAttributeOnAppCall,
 * testAttributeOnAppCall, testNestedAttributeOnAppCall,
 * testParameterIsPassedToContextualAttributeResolver and
 * testParameterIsPassedToContextualAttributeResolverOnAppCall (call()
 * parameter injection and the reflected parameter given to resolvers).
 */
final class ContextualAttributeBindingTest extends TestCase {
    public function testDependencyCanBeResolvedFromAttributeBinding(): void {
        $container = new Container();

        $container->bind<AttributeTestContract>(
            $_ ==> new AttributeTestImplB(),
        );
        $container->whenHasAttribute<AttributeThatResolvesContractImpl>(
            ($attribute, $_container) ==> $attribute->name === 'A'
                ? new AttributeTestImplA()
                : new AttributeTestImplB(),
        );
        $container->bind<HasAttributeThatResolvesToImplA>(
            $c ==> new HasAttributeThatResolvesToImplA(
                $c->resolveFromAttribute(
                    new AttributeThatResolvesContractImpl('A'),
                ) as AttributeTestContract,
            ),
        );
        $container->bind<HasAttributeThatResolvesToImplB>(
            $c ==> new HasAttributeThatResolvesToImplB(
                $c->resolveFromAttribute(
                    new AttributeThatResolvesContractImpl('B'),
                ) as AttributeTestContract,
            ),
        );

        $classA = $container->make<HasAttributeThatResolvesToImplA>();

        self::assertInstanceOf(HasAttributeThatResolvesToImplA::class, $classA);
        self::assertInstanceOf(AttributeTestImplA::class, $classA->property);

        $classB = $container->make<HasAttributeThatResolvesToImplB>();

        self::assertInstanceOf(HasAttributeThatResolvesToImplB::class, $classB);
        self::assertInstanceOf(AttributeTestImplB::class, $classB->property);
    }

    public function testSimpleDependencyCanBeResolvedCorrectlyFromGiveAttributeBinding(
    ): void {
        $container = new Container();

        $container->bind<AttributeTestContract>(
            $_ ==> new AttributeTestImplA(),
        );
        $container->bind<SimpleDependency>($_ ==> new SimpleDependency());
        $container->bind<GiveTestSimple>(
            $c ==> new GiveTestSimple(
                $c->resolveFromAttribute(new Give(SimpleDependency::class))
                    as AttributeTestContract,
            ),
        );

        $resolution = $container->make<GiveTestSimple>();

        self::assertInstanceOf(
            SimpleDependency::class,
            $resolution->dependency,
        );
    }

    public function testComplexDependencyCanBeResolvedCorrectlyFromGiveAttributeBinding(
    ): void {
        $container = new Container();

        $container->bind<ComplexDependency>(
            $c ==> new ComplexDependency(
                $c->getParameterOverride('param') === true,
            ),
        );
        $container->bind<GiveTestComplex>(
            $c ==> new GiveTestComplex(
                $c->resolveFromAttribute(
                    new Give(ComplexDependency::class, dict['param' => true]),
                ) as ComplexDependency,
            ),
        );

        $resolution = $container->make<GiveTestComplex>();

        self::assertInstanceOf(
            ComplexDependency::class,
            $resolution->dependency,
        );
        self::assertTrue($resolution->dependency->param);
    }

    public function testScalarDependencyCanBeResolvedFromAttributeBinding(
    ): void {
        $container = new Container();
        $container->singleton<ConfigRepository>(
            $_ ==> new Repository(dict[
                'app' => dict[
                    'timezone' => 'Europe/Paris',
                ],
            ]),
        );

        $container->whenHasAttribute<ConfigValue>(
            ($attribute, $container) ==>
                $container->make<ConfigRepository>()->get($attribute->key),
        );
        $container->bind<HasConfigValueProperty>(
            $c ==> new HasConfigValueProperty(
                (string)$c->resolveFromAttribute(
                    new ConfigValue('app.timezone'),
                ),
            ),
        );

        $class = $container->make<HasConfigValueProperty>();

        self::assertInstanceOf(HasConfigValueProperty::class, $class);
        self::assertSame('Europe/Paris', $class->timezone);
    }

    public function testScalarDependencyCanBeResolvedFromAttributeResolveMethod(
    ): void {
        $container = new Container();
        $container->singleton<ConfigRepository>(
            $_ ==> new Repository(dict[
                'app' => dict[
                    'env' => 'production',
                ],
            ]),
        );
        $container->bind<HasConfigValueWithResolveProperty>(
            $c ==> new HasConfigValueWithResolveProperty(
                (string)$c->resolveFromAttribute(new ConfigValue('app.env')),
            ),
        );

        $class = $container->make<HasConfigValueWithResolveProperty>();

        self::assertInstanceOf(
            HasConfigValueWithResolveProperty::class,
            $class,
        );
        self::assertSame('production', $class->env);
    }

    public function testAuthAttribute(): void {
        $container = new Container();
        $factory = new RecordingAuthFactory();
        $container->singleton<\HackCompat\Support\Facades\AuthBinding>(
            $_ ==> new \HackCompat\Support\Facades\AuthBinding($factory),
        );
        $container->bind<GuardTest>(
            $c ==> new GuardTest(
                (new \Illuminate\Container\Attributes\Auth('foo'))->resolve($c),
                (new \Illuminate\Container\Attributes\Auth('bar'))->resolve($c),
                (new \Illuminate\Container\Attributes\Auth())->resolve($c),
            ),
        );

        $resolved = $container->make<GuardTest>();

        self::assertSame(vec['foo', 'bar', null], $factory->requested);
        self::assertSame('foo', ($resolved->foo as NamedGuard)->name);
        self::assertSame('bar', ($resolved->bar as NamedGuard)->name);
        self::assertNull(($resolved->default as NamedGuard)->name);
    }

    public function testConfigAttribute(): void {
        $container = new Container();
        $container->singleton<ConfigRepository>(
            $_ ==> new Repository(dict['foo' => 'foo', 'bar' => 'bar']),
        );
        $container->bind<ConfigTest>(
            $c ==> new ConfigTest(
                (string)$c->resolveFromAttribute(new Config('foo')),
                (string)$c->resolveFromAttribute(new Config('bar')),
            ),
        );

        $resolved = $container->make<ConfigTest>();

        self::assertSame('foo', $resolved->foo);
        self::assertSame('bar', $resolved->bar);
    }

    public function testContextAttribute(): void {
        $container = new Container();

        $container->singleton<ContextRepository>($_ ==> {
            $context = new ContextRepository();
            $context->add('foo', 'foo');

            return $context;
        });
        $container->bind<ContextTest>(
            $c ==> new ContextTest(
                (string)$c->resolveFromAttribute(new Context('foo')),
            ),
        );

        $resolved = $container->make<ContextTest>();

        self::assertSame('foo', $resolved->foo);
    }

    public function testTagAttribute(): void {
        $container = new Container();
        $container->bind<SimpleDependency>($_ ==> new SimpleDependency());
        $container->bind<AttributeTestImplA>($_ ==> new AttributeTestImplA());
        $container->tag<SimpleDependency>('numbers');
        $container->tag<AttributeTestImplA>('numbers');

        $value = $container->call($c ==> (new Tag('numbers'))->resolve($c));

        $values = vec($value);
        self::assertCount(2, $values);
        self::assertInstanceOf(SimpleDependency::class, $values[0]);
        self::assertInstanceOf(AttributeTestImplA::class, $values[1]);
    }
}

final class AttributeThatResolvesContractImpl
    implements ContextualAttribute<AttributeTestContract> {
    public function __construct(public string $name) {}

    public function resolve(Container $_container): AttributeTestContract {
        throw new \LogicException('Resolved by the whenHasAttribute() handler');
    }
}

interface AttributeTestContract {}

final class AttributeTestImplA implements AttributeTestContract {}

final class AttributeTestImplB implements AttributeTestContract {}

final class HasAttributeThatResolvesToImplA {
    public function __construct(public AttributeTestContract $property) {}
}

final class HasAttributeThatResolvesToImplB {
    public function __construct(public AttributeTestContract $property) {}
}

final class ConfigValue implements ContextualAttribute<mixed> {
    public function __construct(public string $key) {}

    public function resolve(Container $container): mixed {
        return $container->make<ConfigRepository>()->get($this->key);
    }
}

final class HasConfigValueProperty {
    public function __construct(public string $timezone) {}
}

final class HasConfigValueWithResolveProperty {
    public function __construct(public string $env) {}
}

final class SimpleDependency implements AttributeTestContract {}

final class ComplexDependency {
    public function __construct(public bool $param) {}
}

final class GiveTestSimple {
    public function __construct(public AttributeTestContract $dependency) {}
}

final class GiveTestComplex {
    public function __construct(public ComplexDependency $dependency) {}
}

final class NamedGuard
    implements \Illuminate\Contracts\Auth\Guard<
        \Illuminate\Contracts\Auth\Authenticatable,
    > {
    public function __construct(public ?string $name) {}

    public async function user(
        \Illuminate\Http\Request $_,
    ): Awaitable<?\Illuminate\Contracts\Auth\Authenticatable> {
        return null;
    }

    public async function id(\Illuminate\Http\Request $_): Awaitable<?string> {
        return null;
    }

    public async function check(\Illuminate\Http\Request $_): Awaitable<bool> {
        return false;
    }

    public async function guest(\Illuminate\Http\Request $_): Awaitable<bool> {
        return true;
    }

    public function hasUser(\Illuminate\Http\Request $_): bool {
        return false;
    }

    public async function validate(
        dict<string, string> $_credentials = dict[],
    ): Awaitable<bool> {
        return false;
    }

    public async function setUser(
        \Illuminate\Http\Request $_,
        \Illuminate\Contracts\Auth\Authenticatable $_user,
    ): Awaitable<this> {
        return $this;
    }
}

final class RecordingAuthFactory
    implements \Illuminate\Contracts\Auth\Factory<
        \Illuminate\Contracts\Auth\Authenticatable,
    > {
    public vec<?string> $requested = vec[];

    public function guard(
        ?string $name = null,
        ?\Illuminate\Http\Request $_request = null,
    ): \Illuminate\Contracts\Auth\Guard<
        \Illuminate\Contracts\Auth\Authenticatable,
    > {
        $this->requested[] = $name;
        return new NamedGuard($name);
    }

    public function shouldUse(
        \Illuminate\Http\Request $_,
        ?string $_name,
    ): void {}
}

final class GuardTest {
    public function __construct(
        public \Illuminate\Contracts\Auth\Guard<
            \Illuminate\Contracts\Auth\Authenticatable,
        > $foo,
        public \Illuminate\Contracts\Auth\Guard<
            \Illuminate\Contracts\Auth\Authenticatable,
        > $bar,
        public \Illuminate\Contracts\Auth\Guard<
            \Illuminate\Contracts\Auth\Authenticatable,
        > $default,
    ) {}
}

final class ConfigTest {
    public function __construct(public string $foo, public string $bar) {}
}

final class ContextTest {
    public function __construct(public string $foo) {}
}

<<__EntryPoint>>
async function laravel_container_contextual_attribute_binding_test(
): Awaitable<void> {
    await (new ContextualAttributeBindingTest())->run();
}
