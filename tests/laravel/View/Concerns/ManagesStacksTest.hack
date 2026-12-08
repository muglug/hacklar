namespace Hacklar\Test\Laravel\View\Concerns;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\View\Concerns\ManagesStacks;

/**
 * Port of laravel/framework tests/View/Concerns/ManagesStacksTest.php.
 *
 * The trait declares the render count it reads, so FakeViewFactory only
 * uses the trait. Nothing is left out.
 */
final class ManagesStacksTest extends TestCase {
    public function testStackIsEmpty(): void {
        self::assertTrue((new FakeViewFactory())->isStackEmpty('my-stack'));
    }

    public function testStackIsNotEmptyWithPushedContent(): void {
        $object = new FakeViewFactory();
        $object->startPush('my-stack', 'some pushed content');
        self::assertFalse($object->isStackEmpty('my-stack'));
    }

    public function testStackIsNotEmptyWithPrependedContent(): void {
        $object = new FakeViewFactory();
        $object->startPrepend('my-stack', 'some prepended content');
        self::assertFalse($object->isStackEmpty('my-stack'));
    }
}

final class FakeViewFactory {
    use ManagesStacks;
}

<<__EntryPoint>>
async function laravel_view_manages_stacks_test(): Awaitable<void> {
    await (new ManagesStacksTest())->run();
}
