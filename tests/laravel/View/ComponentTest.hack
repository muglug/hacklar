namespace Hacklar\Test\Laravel\View;

use type HackCompat\View\ViewRegistry;
use type HackCompat\View\Engines\CallbackEngine;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Support\HtmlString;
use type Illuminate\View\{Component, ComponentSlot, Factory, View};
use type Illuminate\View\Concerns\ComponentView;
use type Illuminate\View\Engines\EngineResolver;

/**
 * Port of laravel/framework tests/View/ComponentTest.php.
 *
 * The container holds a real Factory over a ViewRegistry with an "alert"
 * callback view, rather than Factory and Config doubles; tearDown() also
 * resets the container instance and the component factory and resolver.
 * The view() helper is not ported, so testRegularViewsGetReturnedUsingViewHelper
 * makes the view through the container's factory. Component closures
 * return a component result rather than an inline Blade template, so
 * testRenderingStringClosureFromComponent's closure returns an
 * HtmlString. A component built without a resolver cannot be resolved
 * from its data (Hack has no reflection-based construction), so
 * testResolveWithUnresolvableDependency expects that LogicException. The
 * factory is read through a public wrapper rather than a bound closure.
 * testDataOnlyIncludesNonStaticNonIgnoredPublicProperties lists the
 * properties in variables(), as Hack components do.
 *
 * Left out (inline Blade templates and RawTemplate need the Blade
 * compiler): testInlineViewsGetCreated, testRawTemplatesGetCreated,
 * testRawTemplatesAreNeverResolvedAsViewNames,
 * testRenderingRawTemplateClosureFromComponent,
 * testBladeViewCacheWithRawTemplateComponent, the RawTemplate half of
 * testRawTemplatesDoNotShareCacheWithViewNames,
 * testBladeViewCacheWithRegularViewNameViewComponent,
 * testBladeViewCacheWithInlineViewComponent and
 * testBladeViewCacheWithInlineViewComponentWhereRenderDependsOnProps.
 * Left out (construction from constructor parameters needs reflection or
 * the container's autowiring): testResolveDependenciesWithoutContainer and
 * testResolveDependenciesWithContainerIfNecessary.
 */
final class ComponentTest extends TestCase {
    private ?Factory $viewFactory = null;

    <<__Override>>
    protected function setUp(): void {
        $container = new Container();

        $views = new ViewRegistry();
        $views->callback('alert', async $_ ==> 'alert');
        $resolver = new EngineResolver();
        $resolver->register('callback', () ==> new CallbackEngine($views));
        $factory = new Factory($resolver, $views);
        $this->viewFactory = $factory;

        $container->instance<Factory>($factory);

        Container::setInstance($container);
    }

    <<__Override>>
    protected function tearDown(): void {
        Container::setInstance(null);
        Component::flushCache();
        Component::forgetFactory();
        Component::resolveComponentsUsing(null);
    }

    public function testRawTemplatesDoNotShareCacheWithViewNames(): void {
        self::assertSame(
            'alert',
            (new TestViewNameOrRawTemplateComponent('alert'))->resolveView(),
        );
    }

    public function testRegularViewsGetReturnedUsingViewHelper(): void {
        $component = new TestRegularViewComponentUsingViewHelper();

        $view = $component->resolveView();
        self::assertInstanceOf(View::class, $view);
        self::assertSame('alert', ($view as View)->name());
    }

    public function testRenderingStringClosureFromComponent(): void {
        $component = new TestStringClosureComponent();

        $closure = $component->resolveView();

        self::assertFalse(
            $closure is string ||
                $closure is View ||
                $closure is HtmlString ||
                $closure is \Facebook\XHP\Core\node,
        );
        if (
            $closure is string ||
            $closure is View ||
            $closure is HtmlString ||
            $closure is \Facebook\XHP\Core\node
        )
            return;
        $result = $closure(dict[]);

        self::assertInstanceOf(HtmlString::class, $result);
        self::assertSame(
            '<p>Hello World</p>',
            ($result as HtmlString)->toHtml(),
        );
    }

    public function testRegularViewsGetReturnedUsingViewMethod(): void {
        $component = new TestRegularViewComponentUsingViewMethod();

        $view = $component->resolveView();
        self::assertInstanceOf(View::class, $view);
        self::assertSame('alert', ($view as View)->name());
    }

    public function testRegularViewNamesGetReturned(): void {
        $component = new TestRegularViewNameViewComponent();

        self::assertSame('alert', $component->resolveView());
    }

    public function testHtmlableGetReturned(): void {
        $component = new TestHtmlableReturningViewComponent();

        $view = $component->resolveView();

        self::assertInstanceOf(HtmlString::class, $view);
        self::assertSame('<p>Hello foo</p>', ($view as HtmlString)->toHtml());
    }

    public function testResolveWithUnresolvableDependency(): void {
        self::assertThrows(
            \LogicException::class,
            () ==> TestInlineViewComponentWhereRenderDependsOnProps::resolve(
                dict[],
            ),
        );
    }

    public function testResolveComponentsUsing(): void {
        $component = new TestRegularViewNameViewComponent();

        Component::resolveComponentsUsing(($class, $data) ==> {
            self::assertSame(
                TestRegularViewNameViewComponent::class,
                $class,
                // It takes the component class name as the first parameter.
            );
            // It takes the given data as the second parameter.
            self::assertSame(dict['foo' => 'bar'], $data);

            return $component;
        });

        self::assertSame(
            $component,
            TestRegularViewNameViewComponent::resolve(dict['foo' => 'bar']),
        );
    }

    public function testFactoryGetsSharedBetweenComponents(): void {
        $regular = new TestRegularViewNameViewComponent();
        $inline = new TestHtmlableReturningViewComponent();

        self::assertSame($this->viewFactory, $regular->getFactory());

        Container::getInstance()->instance<Factory>(
            new Factory(new EngineResolver(), new ViewRegistry()),
        );
        self::assertSame($this->viewFactory, $inline->getFactory());

        Component::forgetFactory();
        self::assertNotSame($this->viewFactory, $inline->getFactory());
    }

    public function testComponentSlotIsEmpty(): void {
        $slot = new ComponentSlot();

        self::assertTrue($slot->isEmpty());
    }

    public function testComponentSlotSanitizedEmpty(): void {
        // default sanitizer should remove all html tags
        $slot = new ComponentSlot('<!-- test -->');

        $linebreakingSlot = new ComponentSlot("\n  \t");

        $moreComplexSlot = new ComponentSlot('<!--
        <p>commented HTML</p>
        <img border="0" src="" alt="">
        -->');

        self::assertFalse($slot->hasActualContent());
        self::assertFalse($linebreakingSlot->hasActualContent('trim'));
        self::assertFalse($moreComplexSlot->hasActualContent());
    }

    public function testComponentSlotSanitizedNotEmpty(): void {
        // default sanitizer should remove all html tags
        $slot = new ComponentSlot('<!-- test -->not empty');

        $linebreakingSlot = new ComponentSlot("\ntest  \t");

        $moreComplexSlot = new ComponentSlot('before<!--
        <p>commented HTML</p>
        <img border="0" src="" alt="">
        -->after');

        self::assertTrue($slot->hasActualContent());
        self::assertTrue($linebreakingSlot->hasActualContent('trim'));
        self::assertTrue($moreComplexSlot->hasActualContent());
    }

    public function testComponentSlotIsNotEmpty(): void {
        $slot = new ComponentSlot('test');

        $anotherSlot = new ComponentSlot('test<!-- test -->');

        $moreComplexSlot = new ComponentSlot('t<!--
        <p>Look at this cool image:</p>
        <img border="0" src="pic_trulli.jpg" alt="Trulli">
        -->est');

        self::assertTrue($slot->hasActualContent());
        self::assertTrue($anotherSlot->hasActualContent());
        self::assertTrue($moreComplexSlot->hasActualContent());
    }

    public function testDataOnlyIncludesNonStaticNonIgnoredPublicProperties(
    ): void {
        $component = new TestComponentWithStaticAndIgnoredProperties();

        $data = $component->data();

        self::assertSame('bar', $data['visible'] ?? null);
        self::assertFalse(\HH\Lib\C\contains_key($data, 'staticProp'));
        self::assertFalse(\HH\Lib\C\contains_key($data, '__hidden'));
    }
}

final class TestComponentWithStaticAndIgnoredProperties extends Component {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel's stub. */
    public static string $staticProp = 'static';

    public string $__hidden = 'hidden';

    public string $visible = 'bar';

    <<__Override>>
    public function render(): ComponentView {
        return 'Hello';
    }

    <<__Override>>
    protected function variables(): dict<string, mixed> {
        return dict['__hidden' => $this->__hidden, 'visible' => $this->visible];
    }
}

final class TestViewNameOrRawTemplateComponent extends Component {
    public function __construct(protected string $view) {}

    <<__Override>>
    public function render(): ComponentView {
        return $this->view;
    }
}

final class TestInlineViewComponentWhereRenderDependsOnProps extends Component {
    public function __construct(public string $content) {}

    <<__Override>>
    public function render(): ComponentView {
        return $this->content;
    }
}

final class TestRegularViewComponentUsingViewHelper extends Component {
    <<__Override>>
    public function render(): ComponentView {
        return Container::getInstance()->get<Factory>()->make('alert');
    }
}

final class TestRegularViewComponentUsingViewMethod extends Component {
    <<__Override>>
    public function render(): ComponentView {
        return $this->view('alert');
    }
}

final class TestRegularViewNameViewComponent extends Component {
    <<__Override>>
    public function render(): ComponentView {
        return 'alert';
    }

    public function getFactory(): Factory {
        return $this->factory();
    }
}

final class TestHtmlableReturningViewComponent extends Component {
    protected string $title = 'foo';

    <<__Override>>
    public function render(): ComponentView {
        return new HtmlString('<p>Hello '.$this->title.'</p>');
    }

    public function getFactory(): Factory {
        return $this->factory();
    }
}

final class TestStringClosureComponent extends Component {
    protected string $title = 'World';

    <<__Override>>
    public function render(): ComponentView {
        return (dict<string, mixed> $_data) ==>
            new HtmlString('<p>Hello '.$this->title.'</p>');
    }
}

<<__EntryPoint>>
async function laravel_view_component_class_test(): Awaitable<void> {
    await (new ComponentTest())->run();
}
