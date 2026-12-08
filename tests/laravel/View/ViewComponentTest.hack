namespace Hacklar\Test\Laravel\View;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\View\{
    Component,
    ComponentAttributeBag,
    ComponentSlot,
    InvokableComponentVariable,
};
use type Illuminate\View\Concerns\ComponentView;

/**
 * Port of laravel/framework tests/View/ViewComponentTest.php.
 *
 * Laravel's data() collects public properties and methods by reflection;
 * Hack components list them in variables(), wrapping zero-argument
 * methods with createInvokableVariable() and passing other methods as
 * closures, so each stub's variables() lists what PHP would find. Calling
 * a closure read from the mixed data needs an HH_FIXME, and invokable
 * variables are called with invoke(). testIgnoredMethodsAreNotExposedToViewData
 * reads ignoredMethods() through a public wrapper rather than reflection.
 * Nothing is left out.
 */
final class ViewComponentTest extends TestCase {
    public function testDataExposure(): void {
        $component = new TestViewComponent();

        $variables = $component->data();

        self::assertEquals(10, $variables['votes'] ?? null);
        $hello = $variables['hello'] ?? null;
        /* HH_FIXME[4009] A method closure read from the view data. */
        self::assertSame('world', $hello());
        /* HH_FIXME[4009] A method closure read from the view data. */
        self::assertSame('taylor', $hello('taylor'));
    }

    public function testIgnoredMethodsAreNotExposedToViewData(): void {
        $component = new TestIgnoredMethodsViewComponent();

        $data = $component->data();

        self::assertArrayHasKey('hello', $data);
        self::assertFalse(\HH\Lib\C\contains_key($data, 'goodbye'));

        foreach ($component->ignored() as $method) {
            self::assertFalse(\HH\Lib\C\contains_key($data, $method));
        }
    }

    public function testAttributeParentInheritance(): void {
        $component = new TestViewComponent();
        $attributes = new ComponentAttributeBag(
            dict['class' => 'bar', 'type' => 'button'],
        );

        $component->withAttributes(
            dict['class' => 'foo', 'attributes' => $attributes],
        );

        self::assertSame(
            'class="foo bar" type="button"',
            ($component->attributes as nonnull)->__toString(),
        );

        // Test overriding parent class attributes
        $component->withAttributes(
            dict['class' => 'override', 'type' => 'submit'],
        );
        self::assertSame(
            'class="override" type="submit"',
            ($component->attributes as nonnull)->__toString(),
        );
    }

    public function testSlotAttributeParentInheritance(): void {
        $attributes = new ComponentAttributeBag(
            dict['class' => 'bar', 'type' => 'button'],
        );

        $slot = new ComponentSlot('test', dict[
            'class' => 'foo',
            'attributes' => $attributes,
        ]);

        self::assertSame(
            'class="foo bar" type="button"',
            $slot->attributes->__toString(),
        );

        // Test overriding parent class attributes
        $slot->withAttributes(dict['class' => 'override', 'type' => 'submit']);
        self::assertSame(
            'class="override" type="submit"',
            $slot->attributes->__toString(),
        );
    }

    public function testPublicMethodsWithNoArgsAreConvertedToStringableCallablesInvokedAndNotCached(
    ): void {
        $component = new TestSampleViewComponent();

        self::assertEquals(0, $component->counter);
        self::assertEquals(0, TestSampleViewComponent::$publicStaticCounter);
        $variables = $component->data();
        self::assertEquals(0, $component->counter);
        self::assertEquals(0, TestSampleViewComponent::$publicStaticCounter);

        $noArgs = ($variables['noArgs'] ?? null) as InvokableComponentVariable;
        self::assertSame('noArgs val', $noArgs->invoke());
        self::assertSame('noArgs val', $noArgs->__toString());
        self::assertEquals(0, $variables['counter'] ?? null);

        // make sure non-public members are not invoked nor counted.
        self::assertEquals(2, $component->counter);
        self::assertArrayHasKey('publicHello', $variables);
        self::assertFalse(\HH\Lib\C\contains_key($variables, 'protectedHello'));
        self::assertFalse(\HH\Lib\C\contains_key($variables, 'privateHello'));

        self::assertFalse(
            \HH\Lib\C\contains_key($variables, 'publicStaticCounter'),
        );
        self::assertFalse(
            \HH\Lib\C\contains_key($variables, 'protectedCounter'),
        );
        self::assertFalse(\HH\Lib\C\contains_key($variables, 'privateCounter'));

        // test each time we invoke data(), the non-argument methods aren't invoked
        self::assertEquals(2, $component->counter);
        $component->data();
        self::assertEquals(2, $component->counter);
        $component->data();
        self::assertEquals(2, $component->counter);
    }

    public function testItIgnoresExceptedMethodsAndProperties(): void {
        $component = new TestExceptedViewComponent();
        $variables = $component->data();

        // Ignored methods (with no args) are not invoked behind the scenes.
        self::assertSame('Otwell', $component->taylor);

        self::assertFalse(\HH\Lib\C\contains_key($variables, 'hello'));
        self::assertFalse(\HH\Lib\C\contains_key($variables, 'hello2'));
        self::assertFalse(\HH\Lib\C\contains_key($variables, 'taylor'));
    }

    public function testMethodsOverridePropertyValues(): void {
        $component = new TestHelloPropertyHelloMethodComponent();
        $variables = $component->data();
        self::assertArrayHasKey('hello', $variables);
        $hello = $variables['hello'] ?? null;
        /* HH_FIXME[4009] A method closure read from the view data. */
        self::assertSame('world', $hello());

        // protected methods do not override public properties.
        self::assertArrayHasKey('world', $variables);
        self::assertSame('world property', $variables['world'] ?? null);
    }
}

final class TestViewComponent extends Component {
    public int $votes = 10;

    <<__Override>>
    public function render(): ComponentView {
        return 'test';
    }

    public function hello(string $string = 'world'): string {
        return $string;
    }

    <<__Override>>
    protected function variables(): dict<string, mixed> {
        return dict[
            'votes' => $this->votes,
            'hello' => (string $string = 'world') ==> $this->hello($string),
        ];
    }
}

final class TestIgnoredMethodsViewComponent extends Component {
    protected vec<string> $except = vec['goodbye'];

    <<__Override>>
    public function render(): ComponentView {
        return 'test';
    }

    public function hello(): string {
        return 'hello world';
    }

    public function goodbye(): string {
        return 'goodbye';
    }

    public function ignored(): vec<string> {
        return $this->ignoredMethods();
    }

    <<__Override>>
    protected function variables(): dict<string, mixed> {
        return dict[
            'hello' => $this->createInvokableVariable(() ==> $this->hello()),
            'goodbye' =>
                $this->createInvokableVariable(() ==> $this->goodbye()),
        ];
    }
}

final class TestSampleViewComponent extends Component {
    public int $counter = 0;

    public static int $publicStaticCounter = 0;

    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel's stub. */
    protected int $protectedCounter = 0;

    /* HAKANA_IGNORE[UnusedPrivateProperty] Laravel's stub. */
    private int $privateCounter = 0;

    <<__Override>>
    public function render(): ComponentView {
        return 'test';
    }

    public function publicHello(string $string = 'world'): string {
        $this->counter = 100;

        return $string;
    }

    public function noArgs(): string {
        $this->counter++;

        return 'noArgs val';
    }

    protected function protectedHello(): void {
        $this->counter++;
    }

    private function privateHello(): void {
        $this->counter++;
    }

    <<__Override>>
    protected function variables(): dict<string, mixed> {
        return dict[
            'counter' => $this->counter,
            'publicHello' => (string $string = 'world') ==>
                $this->publicHello($string),
            'noArgs' => $this->createInvokableVariable(() ==> $this->noArgs()),
        ];
    }
}

final class TestExceptedViewComponent extends Component {
    protected vec<string> $except = vec['hello', 'hello2', 'taylor'];

    public string $taylor = 'Otwell';

    public function hello(string $string = 'world'): string {
        return $string;
    }

    public function hello2(): string {
        $this->taylor = '';
        return $this->taylor;
    }

    <<__Override>>
    public function render(): ComponentView {
        return 'test';
    }

    <<__Override>>
    protected function variables(): dict<string, mixed> {
        return dict[
            'taylor' => $this->taylor,
            'hello' => (string $string = 'world') ==> $this->hello($string),
            'hello2' => $this->createInvokableVariable(() ==> $this->hello2()),
        ];
    }
}

final class TestHelloPropertyHelloMethodComponent extends Component {
    <<__Override>>
    public function render(): ComponentView {
        return 'test';
    }

    public string $hello = 'hello property';

    public string $world = 'world property';

    public function hello(string $string = 'world'): string {
        return $string;
    }

    protected function world(string $string = 'world'): string {
        return $string;
    }

    <<__Override>>
    protected function variables(): dict<string, mixed> {
        // Methods override properties of the same name, as in Laravel's
        // array_merge of properties and then methods.
        return dict[
            'hello' => (string $string = 'world') ==> $this->hello($string),
            'world' => $this->world,
        ];
    }
}

<<__EntryPoint>>
async function laravel_view_component_test(): Awaitable<void> {
    await (new ViewComponentTest())->run();
}
