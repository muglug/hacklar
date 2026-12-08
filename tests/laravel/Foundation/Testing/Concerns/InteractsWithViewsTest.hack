namespace Hacklar\Test\Laravel\Foundation\Testing\Concerns;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Support\HtmlString;
use type Illuminate\View\Component;
use type Illuminate\View\Concerns\ComponentView;

/**
 * Port of laravel/framework
 * tests/Foundation/Testing/Concerns/InteractsWithViewsTest.php.
 *
 * component() takes the component instance, as Hack cannot build it from
 * its class by reflection, and is awaited. Laravel's TestComponent
 * forwards property reads and method calls to the component through
 * __get/__call; here the component is its public $component property.
 * A component renders literal HTML as an HtmlString.
 *
 * Left out:
 * - testBladeCorrectlyRendersString: there is no Blade compiler.
 * - testComponentMacroable: TestComponent is not macroable.
 */
final class InteractsWithViewsTest extends ApplicationTestCase {
    public async function testComponentCanAccessPublicProperties(
    ): Awaitable<void> {
        $component = await $this->component(new ExampleComponent());
        $example = $component->component as ExampleComponent;
        self::assertSame('bar', $example->foo);
        self::assertSame('hello', $example->speak());
        $component->assertSee('content');
    }

    public async function testComponentRendersFromItsData(): Awaitable<void> {
        $component = await $this->component(new GreetingComponent());
        $component->assertSee('Hello Taylor')->assertDontSee('Goodbye');
    }
}

final class ExampleComponent extends Component {
    public string $foo = 'bar';

    public function speak(): string {
        return 'hello';
    }

    <<__Override>>
    public function render(): ComponentView {
        return new HtmlString('rendered content');
    }
}

final class GreetingComponent extends Component {
    <<__Override>>
    protected function variables(): dict<string, mixed> {
        return dict['name' => 'Taylor'];
    }

    <<__Override>>
    public function render(): ComponentView {
        return (dict<string, mixed> $data) ==>
            new HtmlString('Hello '.(($data['name'] ?? '') as string));
    }
}

<<__EntryPoint>>
async function laravel_foundation_testing_interacts_with_views_test(
): Awaitable<void> {
    await (new InteractsWithViewsTest())->run();
}
