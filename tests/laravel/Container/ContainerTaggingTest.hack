namespace Hacklar\Test\Laravel\Container;

use type HH\Lib\Ref;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;

/**
 * Port of laravel/framework tests/Container/ContainerTaggingTest.php.
 *
 * tag() takes the service as a type argument and the tags as strings, so
 * Laravel's array of abstracts becomes one tag() call per service. The
 * stubs are bound with factories, as the container does not autowire. In
 * testTaggedServicesAreLazyLoaded a factory counts its calls instead of a
 * partial mock of make().
 */
final class ContainerTaggingTest extends TestCase {
    public function testContainerTags(): void {
        $container = self::container();
        $container->tag<TaggedStub>('foo', 'bar');
        $container->tag<TaggedStubTwo>('foo');

        self::assertCount(1, $container->tagged('bar'));
        self::assertCount(2, $container->tagged('foo'));

        $fooResults = vec[];
        foreach ($container->tagged('foo') as $foo) {
            $fooResults[] = $foo;
        }

        $barResults = vec[];
        foreach ($container->tagged('bar') as $bar) {
            $barResults[] = $bar;
        }

        self::assertInstanceOf(TaggedStub::class, $fooResults[0]);
        self::assertInstanceOf(TaggedStub::class, $barResults[0]);
        self::assertInstanceOf(TaggedStubTwo::class, $fooResults[1]);

        $container = self::container();
        $container->tag<TaggedStub>('foo');
        $container->tag<TaggedStubTwo>('foo');
        self::assertCount(2, $container->tagged('foo'));

        $fooResults = vec[];
        foreach ($container->tagged('foo') as $foo) {
            $fooResults[] = $foo;
        }

        self::assertInstanceOf(TaggedStub::class, $fooResults[0]);
        self::assertInstanceOf(TaggedStubTwo::class, $fooResults[1]);

        self::assertCount(0, $container->tagged('this_tag_does_not_exist'));
    }

    public function testTaggedServicesAreLazyLoaded(): void {
        $made = new Ref(0);
        $container = new Container();
        $container->bind<TaggedStub>($_ ==> {
            $made->value++;
            return new TaggedStub();
        });
        $container->bind<TaggedStubTwo>($_ ==> {
            $made->value++;
            return new TaggedStubTwo();
        });
        $container->tag<TaggedStub>('foo');
        $container->tag<TaggedStubTwo>('foo');

        $fooResults = vec[];
        foreach ($container->tagged('foo') as $foo) {
            $fooResults[] = $foo;
            break;
        }

        self::assertSame(1, $made->value);
        self::assertCount(2, $container->tagged('foo'));
        self::assertInstanceOf(TaggedStub::class, $fooResults[0]);
    }

    public function testLazyLoadedTaggedServicesCanBeLoopedOverMultipleTimes(
    ): void {
        $container = self::container();
        $container->tag<TaggedStub>('foo');
        $container->tag<TaggedStubTwo>('foo');

        $services = $container->tagged('foo');

        $fooResults = vec[];
        foreach ($services as $foo) {
            $fooResults[] = $foo;
        }

        self::assertInstanceOf(TaggedStub::class, $fooResults[0]);
        self::assertInstanceOf(TaggedStubTwo::class, $fooResults[1]);

        $fooResults = vec[];
        foreach ($services as $foo) {
            $fooResults[] = $foo;
        }

        self::assertInstanceOf(TaggedStub::class, $fooResults[0]);
        self::assertInstanceOf(TaggedStubTwo::class, $fooResults[1]);
    }

    private static function container(): Container {
        $container = new Container();
        $container->bind<TaggedStub>($_ ==> new TaggedStub());
        $container->bind<TaggedStubTwo>($_ ==> new TaggedStubTwo());
        return $container;
    }
}

interface TaggedContractStub {}

final class TaggedStub implements TaggedContractStub {}

final class TaggedStubTwo implements TaggedContractStub {}

<<__EntryPoint>>
async function laravel_container_tagging_test(): Awaitable<void> {
    await (new ContainerTaggingTest())->run();
}
