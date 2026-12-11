namespace Hacklar\Test\Laravel\View;

use type HH\Lib\Ref;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Support\{Arrayable, Renderable};
use type Illuminate\Contracts\View\{Engine, ViewHints};
use type Illuminate\Support\{MessageBag, ViewErrorBag};
use type Illuminate\View\{Factory, View, ViewFinderInterface};
use type Illuminate\View\Engines\EngineResolver;

/**
 * Port of laravel/framework tests/View/ViewTest.php.
 *
 * The factory is real (Factory is not mocked here): its render count,
 * composers, shared data and sections are observed through its public
 * API, and the engine is ViewTestEngine, which records the path and data
 * it renders. render() callbacks return replacement contents or null, and
 * renderSections() returns the factory's sections. Rendering is async.
 * The ArrayAccess and object-data tests call the offset*() methods, and
 * DataObjectStub's public property is passed as a dict, as Hack has no
 * object-to-array conversion. Data is read with getData() or offsetGet()
 * where Laravel reads $view->name.
 *
 * Left out: the with*() magic methods in testDataCanBeSetOnView,
 * testViewMagicMethods (__get, __set, __isset, __unset) and
 * testViewBadMethod (__call) — Hack has no such magic. Hack allows
 * (string) only on primitives, so the cast is a __toString() call (which
 * joins the async render()) in testToStringRendersTheView.
 */
final class ViewTest extends TestCase {
    public function testDataCanBeSetOnView(): void {
        $view = $this->getView();
        $view->with('foo', 'bar');
        $view->with(dict['baz' => 'boom']);
        self::assertEquals(
            dict['foo' => 'bar', 'baz' => 'boom'],
            $view->getData(),
        );
    }

    public async function testRenderProperlyRendersView(): Awaitable<void> {
        $view = $this->getView(dict['foo' => 'bar']);
        $factory = $view->getFactory();
        $factory->share('shared', 'foo');
        $composed = new Ref(0);
        $factory->composer('view', $composedView ==> {
            self::assertSame($view, $composedView);
            self::assertFalse($factory->doneRendering());
            $composed->value++;
            return null;
        });
        $factory->startSection('foo', 'bar');

        $callback = ($rendered, $contents) ==> {
            self::assertSame($view, $rendered);
            self::assertSame('contents', $contents);
            return null;
        };

        self::assertSame('contents', await $view->render($callback));
        self::assertSame(1, $composed->value);
        self::assertSame('path', self::engine($view)->path);
        self::assertSame(
            dict['__env' => $factory, 'shared' => 'foo', 'foo' => 'bar'],
            self::engine($view)->data,
        );
        self::assertTrue($factory->doneRendering());
        // flushStateIfDoneRendering() flushed the sections.
        self::assertFalse($factory->hasSection('foo'));
    }

    public async function testRenderHandlingCallbackReturnValues(
    ): Awaitable<void> {
        $view = $this->getView();

        self::assertSame(
            'new contents',
            await $view->render(($_view, $_contents) ==> 'new contents'),
        );

        self::assertEmpty(await $view->render(($_view, $_contents) ==> ''));

        self::assertSame(
            'contents',
            await $view->render(($_view, $_contents) ==> null),
        );
        self::assertSame(3, self::engine($view)->renders);
    }

    public async function testRenderSectionsReturnsEnvironmentSections(
    ): Awaitable<void> {
        $view = $this->getView();
        $view->getFactory()->startSection('foo', 'bar');
        // The render is still in progress, so the sections are kept.
        $view->getFactory()->incrementRender();

        self::assertEquals(dict['foo' => 'bar'], await $view->renderSections());
    }

    public async function testSectionsAreNotFlushedWhenNotDoneRendering(
    ): Awaitable<void> {
        $view = $this->getView(dict['foo' => 'bar']);
        $factory = $view->getFactory();
        $factory->incrementRender();
        $factory->startSection('foo', 'bar');

        self::assertSame('contents', await $view->render());
        self::assertSame('contents', await $view->render());
        self::assertTrue($factory->hasSection('foo'));
        self::assertSame(2, self::engine($view)->renders);
    }

    // The (string) cast of testSectionsAreNotFlushedWhenNotDoneRendering,
    // outside an async test as __toString() joins render().
    public function testToStringRendersTheView(): void {
        $view = $this->getView(dict['foo' => 'bar']);
        $factory = $view->getFactory();
        $factory->incrementRender();
        $factory->startSection('foo', 'bar');

        /* HAKANA_IGNORE[ImplicitAsioJoin] Tests the joining __toString(). */
        self::assertSame('contents', $view->__toString());
        self::assertTrue($factory->hasSection('foo'));
        self::assertSame(1, self::engine($view)->renders);
    }

    public function testViewNestBindsASubView(): void {
        $view = $this->getView();
        $result = $view->nest('key', 'foo', dict['data' => 'data']);

        self::assertInstanceOf(View::class, $result);
        $nested = $view->offsetGet('key') as View;
        self::assertSame('foo', $nested->name());
        self::assertEquals(dict['data' => 'data'], $nested->getData());
    }

    public function testViewAcceptsArrayableImplementations(): void {
        $arrayable = new ViewTestArrayable();

        $view = $this->getView($arrayable);

        self::assertSame('bar', $view->offsetGet('foo'));
        self::assertEquals(vec['qux', 'corge'], $view->offsetGet('baz'));
    }

    public function testViewGettersSetters(): void {
        $view = $this->getView(dict['foo' => 'bar']);
        self::assertSame('view', $view->name());
        self::assertSame('path', $view->getPath());
        $data = $view->getData();
        self::assertSame('bar', $data['foo'] ?? null);
        $view->setPath('newPath');
        self::assertSame('newPath', $view->getPath());
    }

    public function testViewArrayAccess(): void {
        $view = $this->getView(dict['foo' => 'bar']);
        self::assertTrue($view->offsetExists('foo'));
        self::assertSame('bar', $view->offsetGet('foo'));
        $view->offsetSet('foo', 'baz');
        self::assertSame('baz', $view->offsetGet('foo'));
        $view->offsetUnset('foo');
        self::assertFalse($view->offsetExists('foo'));
    }

    public function testViewConstructedWithObjectData(): void {
        $view = $this->getView(dict['foo' => 'bar']);
        self::assertTrue($view->offsetExists('foo'));
        self::assertSame('bar', $view->offsetGet('foo'));
        $view->offsetSet('foo', 'baz');
        self::assertSame('baz', $view->offsetGet('foo'));
        $view->offsetUnset('foo');
        self::assertFalse($view->offsetExists('foo'));
    }

    public async function testViewGatherDataWithRenderable(): Awaitable<void> {
        $view = $this->getView();

        $view->with('renderable', new ViewTestRenderable());
        self::assertSame('contents', await $view->render());
        self::assertSame(
            'text',
            self::engine($view)->data['renderable'] ?? null,
        );
    }

    public async function testViewRenderSections(): Awaitable<void> {
        $view = $this->getView();
        $view->getFactory()->incrementRender();
        $view->getFactory()->startSection('0', 'foo');
        $view->getFactory()->startSection('1', 'bar');

        $sections = await $view->renderSections();
        self::assertSame('foo', $sections['0'] ?? null);
        self::assertSame('bar', $sections['1'] ?? null);
    }

    public function testWithErrors(): void {
        $view = $this->getView();
        $errors = dict['foo' => 'bar', 'qu' => 'ux'];
        self::assertSame($view, $view->withErrors($errors));
        $bag = $view->offsetGet('errors');
        self::assertInstanceOf(ViewErrorBag::class, $bag);
        $bag = $bag as ViewErrorBag;
        $foo = $bag->getBag('default')->get('foo') as vec<_>;
        self::assertSame('bar', $foo[0]);
        $qu = $bag->getBag('default')->get('qu') as vec<_>;
        self::assertSame('ux', $qu[0]);
        $data = dict['foo' => 'baz'];
        self::assertSame($view, $view->withErrors(new MessageBag($data)));
        $bag = $view->offsetGet('errors') as ViewErrorBag;
        $foo = $bag->getBag('default')->get('foo') as vec<_>;
        self::assertSame('baz', $foo[0]);
        self::assertSame(
            $view,
            $view->withErrors(new MessageBag($data), 'login'),
        );
        $bag = $view->offsetGet('errors') as ViewErrorBag;
        $foo = $bag->getBag('login')->get('foo') as vec<_>;
        self::assertSame('baz', $foo[0]);
    }

    protected function getView(
        \Illuminate\Contracts\View\ViewData $data = dict[],
    ): View {
        $resolver = new EngineResolver();
        $resolver->register('callback', () ==> new ViewTestEngine());
        return new View(
            new Factory($resolver, new ViewTestFinder()),
            new ViewTestEngine(),
            'view',
            'path',
            $data,
        );
    }

    private static function engine(View $view): ViewTestEngine {
        return $view->getEngine() as ViewTestEngine;
    }
}

// Renders "contents" and records what it rendered.
final class ViewTestEngine implements Engine {
    public int $renders = 0;
    public ?string $path = null;
    public dict<string, mixed> $data = dict[];

    public async function get(
        string $path,
        dict<string, mixed> $data = dict[],
    ): Awaitable<string> {
        $this->renders++;
        $this->path = $path;
        $this->data = $data;
        return 'contents';
    }
}

final class ViewTestRenderable implements Renderable {
    public async function render(): Awaitable<string> {
        return 'text';
    }
}

final class ViewTestArrayable implements Arrayable<string, mixed> {
    public function toArray(): dict<string, mixed> {
        return dict['foo' => 'bar', 'baz' => vec['qux', 'corge']];
    }
}

// Finds every view at the path "nested.callback".
final class ViewTestFinder implements ViewFinderInterface {
    public function find(string $_view): string {
        return 'nested.callback';
    }

    public function addLocation(string $_location): void {}

    public function prependLocation(string $_location): void {}

    public function addNamespace(string $_namespace, ViewHints $_hints): void {}

    public function prependNamespace(
        string $_namespace,
        ViewHints $_hints,
    ): void {}

    public function replaceNamespace(
        string $_namespace,
        ViewHints $_hints,
    ): void {}

    public function addExtension(string $_extension): void {}

    public function flush(): void {}
}

<<__EntryPoint>>
async function laravel_view_test(): Awaitable<void> {
    await (new ViewTest())->run();
}
