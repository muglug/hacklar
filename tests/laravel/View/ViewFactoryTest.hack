namespace Hacklar\Test\Laravel\View;

use namespace HH\Lib\{C, Str};
use type HH\Lib\Ref;
use type HackCompat\View\{LoopState, ViewRegistry};
use type HackCompat\View\Engines\CallbackEngine;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Translation\Translator;
use type Illuminate\Contracts\View\{Engine, View as ViewContract, ViewHints};
use type Illuminate\Support\{HtmlString, LazyCollection};
use type Illuminate\View\{Factory, View, ViewFinderInterface};
use type Illuminate\View\Engines\EngineResolver;

/**
 * Port of laravel/framework tests/View/ViewFactoryTest.php.
 *
 * The finder, engine and translator doubles are small classes at the end
 * of the file: ViewFactoryTestFinder maps names to paths (others are not
 * found) and records find() and addExtension() calls, and
 * ViewFactoryTestEngine renders fixed contents. The engine resolver is a
 * real one. The component tests render the PHP fixture component.php as a
 * callback view in a ViewRegistry. Laravel's creator and composer tests
 * check the names the factory registers on and dispatches to the event
 * dispatcher; the factory keeps its own listeners here, so they check that
 * the callback runs (or not) for a view of the given name. renderEach's
 * views are callback views rather than mocked make() calls. Section
 * defaults that Laravel passes as a View double are HtmlStrings, as views
 * render asynchronously. Loops are LoopState objects rather than arrays.
 * testFlushStateResetsSlots checks that a component started after the
 * flush has no slots, as the slot stacks are protected.
 * testExceptionsInSectionsAreThrown renders callback views (a view that
 * starts a section and includes a layout that throws) instead of compiled
 * Blade fixtures, and also checks that the callback engine closed the
 * section's output buffer.
 *
 * Left out: testComposersCanBeMassRegistered's ReflectionFunction checks
 * of class-callback closures, testClassCallbacks and
 * testClassCallbacksWithMethods ("Class@method" composers need calling a
 * method by name), testCallComposerCallsProperEvent's dispatcher double
 * (the composer is checked to receive the view instead) and testMacro
 * (macros are not ported).
 */
final class ViewFactoryTest extends TestCase {
    public function testMakeCreatesNewViewInstanceWithProperPathAndEngine(
    ): void {
        $factory = $this->getFactory(dict['view' => 'path.php']);
        $engine = new ViewFactoryTestEngine();
        $factory->getEngineResolver()->register('php', () ==> $engine);
        $created = new Ref(null);
        $factory->creator('view', $view ==> {
            $created->value = $view;
        });
        $factory->addExtension('php', 'php');
        $view =
            $factory->make('view', dict['foo' => 'bar'], dict['baz' => 'boom']);

        self::assertSame($engine, $view->getEngine());
        self::assertSame($created->value, $view);
        self::assertSame(vec['php'], self::finder($factory)->extensions);
        self::assertEquals(
            dict['baz' => 'boom', 'foo' => 'bar'],
            $view->getData(),
        );
    }

    public function testExistsPassesAndFailsViews(): void {
        $factory = $this->getFactory(dict['bar' => 'path.php']);

        self::assertFalse($factory->exists('foo'));
        self::assertTrue($factory->exists('bar'));
    }

    public function testRenderingOnceChecks(): void {
        $factory = $this->getFactory();
        self::assertFalse($factory->hasRenderedOnce('foo'));
        $factory->markAsRenderedOnce('foo');
        self::assertTrue($factory->hasRenderedOnce('foo'));
        $factory->flushState();
        self::assertFalse($factory->hasRenderedOnce('foo'));
    }

    public function testFirstCreatesNewViewInstanceWithProperPath(): void {
        $factory = $this->getFactory(dict['view' => 'path.php']);
        $engine = new ViewFactoryTestEngine();
        $factory->getEngineResolver()->register('php', () ==> $engine);
        $created = new Ref(null);
        $factory->creator('view', $view ==> {
            $created->value = $view;
        });
        $factory->addExtension('php', 'php');
        $view = $factory->first(
            vec['bar', 'view'],
            dict['foo' => 'bar'],
            dict['baz' => 'boom'],
        );

        self::assertInstanceOf(ViewContract::class, $view);
        self::assertSame($engine, $view->getEngine());
        self::assertSame($created->value, $view);
        self::assertSame(
            vec['bar', 'view', 'view'],
            self::finder($factory)->found,
        );
    }

    public function testFirstThrowsInvalidArgumentExceptionIfNoneFound(): void {
        $factory = $this->getFactory();
        $factory->addExtension('php', 'php');
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $factory->first(
                vec['bar', 'view'],
                dict['foo' => 'bar'],
                dict['baz' => 'boom'],
            ),
        );
    }

    public async function testRenderEachCreatesViewForEachItemInArray(
    ): Awaitable<void> {
        $views = new ViewRegistry();
        $views->callback(
            'foo',
            async $data ==> ($data['key'] ?? null) === 'bar' &&
                ($data['value'] ?? null) === 'baz'
                ? 'dayle'
                : (
                    ($data['key'] ?? null) === 'breeze' &&
                    ($data['value'] ?? null) === 'boom'
                        ? 'rees'
                        : 'unexpected'
                ),
        );
        $factory = self::registryFactory($views);

        $result = await $factory->renderEach(
            'foo',
            dict['bar' => 'baz', 'breeze' => 'boom'],
            'value',
        );

        self::assertSame('daylerees', $result);
    }

    public async function testEmptyViewsCanBeReturnedFromRenderEach(
    ): Awaitable<void> {
        $views = new ViewRegistry();
        $views->callback('foo', async $_ ==> 'empty');
        $factory = self::registryFactory($views);

        self::assertSame(
            'empty',
            await $factory->renderEach('view', dict[], 'iterator', 'foo'),
        );
    }

    public async function testRawStringsMayBeReturnedFromRenderEach(
    ): Awaitable<void> {
        self::assertSame(
            'foo',
            await $this->getFactory()
                ->renderEach('foo', dict[], 'item', 'raw|foo'),
        );
    }

    public function testEnvironmentAddsExtensionWithCustomResolver(): void {
        $factory = $this->getFactory(dict['view' => 'path.foo']);

        $engine = new ViewFactoryTestEngine();
        $resolver = () ==> $engine;

        $factory->addExtension('foo', 'bar', $resolver);

        $view = $factory->make('view', dict['data' => 'data']);
        self::assertSame($engine, $view->getEngine());
        self::assertSame(vec['foo'], self::finder($factory)->extensions);
        self::assertSame(
            $engine,
            $factory->getEngineResolver()->resolve('bar'),
        );
    }

    public function testAddingExtensionPrependsNotAppends(): void {
        $factory = $this->getFactory();

        $factory->addExtension('foo', 'bar');

        $extensions = $factory->getExtensions();
        self::assertSame('bar', C\firstx($extensions));
        self::assertSame('foo', C\first_keyx($extensions));
    }

    public function testPrependedExtensionOverridesExistingExtensions(): void {
        $factory = $this->getFactory();

        $factory->addExtension('foo', 'bar');
        $factory->addExtension('baz', 'bar');

        $extensions = $factory->getExtensions();
        self::assertSame('bar', C\firstx($extensions));
        self::assertSame('baz', C\first_keyx($extensions));
        self::assertSame(vec['foo', 'baz'], self::finder($factory)->extensions);
    }

    public function testCallCreatorsDoesDispatchEventsWhenIsNecessary(): void {
        $factory = $this->getFactory();
        $calls = new Ref(0);
        $factory->creator('name', $_ ==> {
            $calls->value++;
            return true;
        });

        $factory->callCreator($this->view($factory, 'name'));
        $factory->callCreator($this->view($factory, 'other'));

        self::assertSame(1, $calls->value);
    }

    public function testCallCreatorsDoesDispatchEventsWhenIsNecessaryUsingNamespacedWildcards(
    ): void {
        $factory = $this->getFactory();
        $calls = new Ref(0);
        $factory->creator('namespaced::*', $_ ==> {
            $calls->value++;
            return true;
        });

        $factory->callCreator(
            $this->view($factory, 'namespaced::my-package-view'),
        );
        $factory->callCreator($this->view($factory, 'welcome'));

        self::assertSame(1, $calls->value);
    }

    public function testCallCreatorsDoesDispatchEventsWhenIsNecessaryUsingNamespacedNestedWildcards(
    ): void {
        $factory = $this->getFactory();
        $calls = new Ref(0);
        $factory->creator(
            vec['namespaced::*', 'welcome'],
            $_ ==> {
                $calls->value++;
                return true;
            },
        );

        $factory->callCreator(
            $this->view($factory, 'namespaced::my-package-view'),
        );
        $factory->callCreator($this->view($factory, 'welcome'));

        self::assertSame(2, $calls->value);
    }

    public function testCallCreatorsDoesDispatchEventsWhenIsNecessaryUsingWildcards(
    ): void {
        $factory = $this->getFactory();
        $calls = new Ref(0);
        $factory->creator('*', $_ ==> {
            $calls->value++;
            return true;
        });

        $factory->callCreator($this->view($factory, 'name'));

        self::assertSame(1, $calls->value);
    }

    public function testCallCreatorsDoesDispatchEventsWhenIsNecessaryUsingNormalizedNames(
    ): void {
        $factory = $this->getFactory();
        $calls = new Ref(0);
        $factory->creator('components.button', $_ ==> {
            $calls->value++;
            return true;
        });

        // Laravel dispatches under the view's own name, so a view named
        // with slashes does not reach a creator registered with dots.
        $factory->callCreator($this->view($factory, 'components/button'));
        $factory->callCreator($this->view($factory, 'components.button'));

        self::assertSame(1, $calls->value);
    }

    public function testCallComposerDoesDispatchEventsWhenIsNecessary(): void {
        $factory = $this->getFactory();
        $calls = new Ref(0);
        $factory->composer('name', $_ ==> {
            $calls->value++;
            return true;
        });

        $factory->callComposer($this->view($factory, 'name'));
        $factory->callCreator($this->view($factory, 'name'));

        self::assertSame(1, $calls->value);
    }

    public function testCallComposerDoesDispatchEventsWhenIsNecessaryAndUsingTheArrayFormat(
    ): void {
        $factory = $this->getFactory();
        $calls = new Ref(0);
        $factory->composer(
            vec['name'],
            $_ ==> {
                $calls->value++;
                return true;
            },
        );

        $factory->callComposer($this->view($factory, 'name'));

        self::assertSame(1, $calls->value);
    }

    public function testCallComposersDoesDispatchEventsWhenIsNecessaryUsingNamespacedWildcards(
    ): void {
        $factory = $this->getFactory();
        $calls = new Ref(0);
        $factory->composer('namespaced::*', $_ ==> {
            $calls->value++;
            return true;
        });

        $factory->callComposer(
            $this->view($factory, 'namespaced::my-package-view'),
        );
        $factory->callComposer($this->view($factory, 'welcome'));

        self::assertSame(1, $calls->value);
    }

    public function testCallComposersDoesDispatchEventsWhenIsNecessaryUsingNamespacedNestedWildcards(
    ): void {
        $factory = $this->getFactory();
        $calls = new Ref(0);
        $factory->composer(
            vec['namespaced::*', 'welcome'],
            $_ ==> {
                $calls->value++;
                return true;
            },
        );

        $factory->callComposer(
            $this->view($factory, 'namespaced::my-package-view'),
        );
        $factory->callComposer($this->view($factory, 'welcome'));

        self::assertSame(2, $calls->value);
    }

    public function testCallComposersDoesDispatchEventsWhenIsNecessaryUsingWildcards(
    ): void {
        $factory = $this->getFactory();
        $calls = new Ref(0);
        $factory->composer('*', $_ ==> {
            $calls->value++;
            return true;
        });

        $factory->callComposer($this->view($factory, 'name'));

        self::assertSame(1, $calls->value);
    }

    public function testCallComposersDoesDispatchEventsWhenIsNecessaryUsingNormalizedNames(
    ): void {
        $factory = $this->getFactory();
        $calls = new Ref(0);
        $factory->composer('components.button', $_ ==> {
            $calls->value++;
            return true;
        });

        $factory->callComposer($this->view($factory, 'components/button'));
        $factory->callComposer($this->view($factory, 'components.button'));

        self::assertSame(1, $calls->value);
    }

    public function testComposersAreProperlyRegistered(): void {
        $factory = $this->getFactory();
        $callback = $factory->composer('foo', $_ ==> 'bar');
        $callback = $callback[0];

        self::assertSame('bar', $callback($this->view($factory, 'foo')));
    }

    public function testComposersCanBeMassRegistered(): void {
        $factory = $this->getFactory();
        $composers = $factory->composers(vec[
            tuple('bar', $_ ==> 'foo'),
            tuple(vec['qux', 'foo'], $_ ==> 'baz'),
        ]);

        self::assertCount(3, $composers);
        self::assertSame('foo', $composers[0]($this->view($factory, 'bar')));
        self::assertSame('baz', $composers[1]($this->view($factory, 'qux')));
    }

    public function testCallComposerCallsProperEvent(): void {
        $factory = $this->getFactory();
        $view = $this->view($factory, 'name');
        $received = new Ref(null);

        $factory->composer('name', $composed ==> {
            $received->value = $composed;
            return true;
        });

        $factory->callComposer($view);

        self::assertSame($view, $received->value);
    }

    public function testComposersAreRegisteredWithSlashAndDot(): void {
        $factory = $this->getFactory();
        $calls = new Ref(0);
        $factory->composer('foo.bar', $_ ==> {
            $calls->value++;
            return null;
        });
        $factory->composer('foo/bar', $_ ==> {
            $calls->value++;
            return null;
        });

        $factory->callComposer($this->view($factory, 'foo.bar'));

        self::assertSame(2, $calls->value);
    }

    public function testRenderCountHandling(): void {
        $factory = $this->getFactory();
        $factory->incrementRender();
        self::assertFalse($factory->doneRendering());
        $factory->decrementRender();
        self::assertTrue($factory->doneRendering());
    }

    public function testYieldDefault(): void {
        $factory = $this->getFactory();
        self::assertSame('hi', $factory->yieldContent('foo', 'hi'));
    }

    public function testYieldDefaultIsEscaped(): void {
        $factory = $this->getFactory();
        self::assertSame(
            '&lt;p&gt;hi&lt;/p&gt;',
            $factory->yieldContent('foo', '<p>hi</p>'),
        );
    }

    public function testYieldDefaultViewIsNotEscapedTwice(): void {
        $factory = $this->getFactory();
        $view = new HtmlString('<p>hi</p>&lt;p&gt;already escaped&lt;/p&gt;');
        self::assertSame(
            '<p>hi</p>&lt;p&gt;already escaped&lt;/p&gt;',
            $factory->yieldContent('foo', $view),
        );
    }

    public function testBasicFragmentHandling(): void {
        $factory = $this->getFactory();
        $factory->startFragment('foo');
        echo 'hi';
        self::assertSame('hi', $factory->stopFragment());
    }

    public function testBasicSectionHandling(): void {
        $factory = $this->getFactory();
        $factory->startSection('foo');
        echo 'hi';
        $factory->stopSection();
        self::assertSame('hi', $factory->yieldContent('foo'));
    }

    public function testBasicSectionDefault(): void {
        $factory = $this->getFactory();
        $factory->startSection('foo', 'hi');
        self::assertSame('hi', $factory->yieldContent('foo'));
    }

    public function testBasicSectionDefaultIsEscaped(): void {
        $factory = $this->getFactory();
        $factory->startSection('foo', '<p>hi</p>');
        self::assertSame(
            '&lt;p&gt;hi&lt;/p&gt;',
            $factory->yieldContent('foo'),
        );
    }

    public function testBasicSectionDefaultViewIsNotEscapedTwice(): void {
        $factory = $this->getFactory();
        $view = new HtmlString('<p>hi</p>&lt;p&gt;already escaped&lt;/p&gt;');
        $factory->startSection('foo', $view);
        self::assertSame(
            '<p>hi</p>&lt;p&gt;already escaped&lt;/p&gt;',
            $factory->yieldContent('foo'),
        );
    }

    public function testSectionExtending(): void {
        $placeholder = Factory::parentPlaceholder('foo');
        $factory = $this->getFactory();
        $factory->startSection('foo');
        echo 'hi '.$placeholder;
        $factory->stopSection();
        $factory->startSection('foo');
        echo 'there';
        $factory->stopSection();
        self::assertSame('hi there', $factory->yieldContent('foo'));
    }

    public function testSectionMultipleExtending(): void {
        $placeholder = Factory::parentPlaceholder('foo');
        $factory = $this->getFactory();
        $factory->startSection('foo');
        echo 'hello '.$placeholder.' nice to see you '.$placeholder;
        $factory->stopSection();
        $factory->startSection('foo');
        echo 'my '.$placeholder;
        $factory->stopSection();
        $factory->startSection('foo');
        echo 'friend';
        $factory->stopSection();
        self::assertSame(
            'hello my friend nice to see you my friend',
            $factory->yieldContent('foo'),
        );
    }

    public async function testComponentHandling(): Awaitable<void> {
        $factory = self::componentFactory();
        $factory->startComponent('component', dict['name' => 'Taylor']);
        $factory->slot('title');
        $factory->slot('website', 'laravel.com', dict[]);
        echo 'title<hr>';
        $factory->endSlot();
        echo 'component';
        $contents = await $factory->renderComponent();
        self::assertSame('title<hr> component Taylor laravel.com', $contents);
    }

    public async function testComponentHandlingUsingViewObject(
    ): Awaitable<void> {
        $factory = self::componentFactory();
        $factory->startComponent(
            $factory->make('component'),
            dict['name' => 'Taylor'],
        );
        $factory->slot('title');
        $factory->slot('website', 'laravel.com', dict[]);
        echo 'title<hr>';
        $factory->endSlot();
        echo 'component';
        $contents = await $factory->renderComponent();
        self::assertSame('title<hr> component Taylor laravel.com', $contents);
    }

    public async function testComponentHandlingUsingClosure(): Awaitable<void> {
        $factory = self::componentFactory();
        $factory->startComponent(
            $data ==> {
                self::assertArrayHasKey('name', $data);
                self::assertSame('Taylor', ($data['name'] ?? null));

                return $factory->make('component');
            },
            dict['name' => 'Taylor'],
        );
        $factory->slot('title');
        $factory->slot('website', 'laravel.com', dict[]);
        echo 'title<hr>';
        $factory->endSlot();
        echo 'component';
        $contents = await $factory->renderComponent();
        self::assertSame('title<hr> component Taylor laravel.com', $contents);
    }

    public async function testComponentHandlingUsingHtmlable(
    ): Awaitable<void> {
        $factory = $this->getFactory();
        $factory->startComponent(new HtmlString('laravel.com'));
        $contents = await $factory->renderComponent();
        self::assertSame('laravel.com', $contents);
    }

    public async function testFlushStateResetsSlots(): Awaitable<void> {
        $factory = $this->getFactory();

        $factory->startComponent(new HtmlString('outer'));
        $factory->slot('title');
        echo 'laravel.com';
        $factory->endSlot();
        // Close the component's own buffer, which the flush leaves open.
        \ob_end_clean();

        $factory->flushState();

        $factory->startComponent(
            $data ==> new HtmlString(
                C\contains_key($data, 'title') ? 'stale slot' : 'no slots',
            ),
        );
        self::assertSame('no slots', await $factory->renderComponent());
    }

    public function testTranslation(): void {
        $container = new Container();
        $container->instance<Translator>(new ViewFactoryTestTranslator());
        $factory = $this->getFactory();
        $factory->setContainer($container);
        $factory->startTranslation(dict['name' => 'taylor']);
        echo 'Foo';
        $string = $factory->renderTranslation();

        self::assertSame('Bar', $string);
    }

    public function testSingleStackPush(): void {
        $factory = $this->getFactory();
        $factory->startPush('foo');
        echo 'hi';
        $factory->stopPush();
        self::assertSame('hi', $factory->yieldPushContent('foo'));
    }

    public function testMultipleStackPush(): void {
        $factory = $this->getFactory();
        $factory->startPush('foo');
        echo 'hi';
        $factory->stopPush();
        $factory->startPush('foo');
        echo ', Hello!';
        $factory->stopPush();
        self::assertSame('hi, Hello!', $factory->yieldPushContent('foo'));
    }

    public function testSingleStackPrepend(): void {
        $factory = $this->getFactory();
        $factory->startPrepend('foo');
        echo 'hi';
        $factory->stopPrepend();
        self::assertSame('hi', $factory->yieldPushContent('foo'));
    }

    public function testMultipleStackPrepend(): void {
        $factory = $this->getFactory();
        $factory->startPrepend('foo');
        echo ', Hello!';
        $factory->stopPrepend();
        $factory->startPrepend('foo');
        echo 'hi';
        $factory->stopPrepend();
        self::assertSame('hi, Hello!', $factory->yieldPushContent('foo'));
    }

    public function testSessionAppending(): void {
        $factory = $this->getFactory();
        $factory->startSection('foo');
        echo 'hi';
        $factory->appendSection();
        $factory->startSection('foo');
        echo 'there';
        $factory->appendSection();
        self::assertSame('hithere', $factory->yieldContent('foo'));
    }

    public function testYieldSectionStopsAndYields(): void {
        $factory = $this->getFactory();
        $factory->startSection('foo');
        echo 'hi';
        self::assertSame('hi', $factory->yieldSection());
    }

    public function testInjectStartsSectionWithContent(): void {
        $factory = $this->getFactory();
        $factory->inject('foo', 'hi');
        self::assertSame('hi', $factory->yieldContent('foo'));
    }

    public function testEmptyStringIsReturnedForNonSections(): void {
        $factory = $this->getFactory();
        self::assertEmpty($factory->yieldContent('foo'));
    }

    public function testSectionFlushing(): void {
        $factory = $this->getFactory();
        $factory->startSection('foo');
        echo 'hi';
        $factory->stopSection();

        self::assertCount(1, $factory->getSections());

        $factory->flushSections();

        self::assertCount(0, $factory->getSections());
    }

    public function testHasSection(): void {
        $factory = $this->getFactory();
        $factory->startSection('foo');
        echo 'hi';
        $factory->stopSection();

        self::assertTrue($factory->hasSection('foo'));
        self::assertFalse($factory->hasSection('bar'));
    }

    public function testSectionMissing(): void {
        $factory = $this->getFactory();
        $factory->startSection('foo');
        echo 'hello world';
        $factory->stopSection();

        self::assertTrue($factory->sectionMissing('bar'));
        self::assertFalse($factory->sectionMissing('foo'));
    }

    public function testGetSection(): void {
        $factory = $this->getFactory();
        $factory->startSection('foo');
        echo 'hi';
        $factory->stopSection();

        self::assertSame('hi', $factory->getSection('foo'));
        self::assertNull($factory->getSection('bar'));
        self::assertSame('default', $factory->getSection('bar', 'default'));
    }

    public function testMakeWithSlashAndDot(): void {
        $factory = $this->getFactory(dict['foo.bar' => 'path.php']);
        $factory->getEngineResolver()
            ->register('php', () ==> new ViewFactoryTestEngine());
        $factory->addExtension('php', 'php');
        $factory->make('foo/bar');
        $factory->make('foo.bar');

        self::assertSame(
            vec['foo.bar', 'foo.bar'],
            self::finder($factory)->found,
        );
    }

    public function testNamespacedViewNamesAreNormalizedProperly(): void {
        $factory =
            $this->getFactory(dict['vendor/package::foo.bar' => 'path.php']);
        $factory->getEngineResolver()
            ->register('php', () ==> new ViewFactoryTestEngine());
        $factory->addExtension('php', 'php');
        $factory->make('vendor/package::foo/bar');
        $factory->make('vendor/package::foo.bar');

        self::assertSame(
            vec['vendor/package::foo.bar', 'vendor/package::foo.bar'],
            self::finder($factory)->found,
        );
    }

    public function testExceptionIsThrownForUnknownExtension(): void {
        $factory = $this->getFactory(dict['view' => 'view.foo']);
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $factory->make('view'),
        );
    }

    public async function testExceptionsInSectionsAreThrown(): Awaitable<void> {
        $views = new ViewRegistry();
        $factory = self::registryFactory($views);
        $views->callback('layout', async $_ ==> {
            throw new \ErrorException('section exception message');
        });
        $views->callback('view', async $_ ==> {
            $factory->startSection('content');
            echo 'section';
            return await $factory->make('layout')->render();
        });
        $level = \ob_get_level();

        await self::assertThrowsAsync(
            \ErrorException::class,
            () ==> $factory->make('view')->render(),
            'section exception message',
        );
        self::assertSame($level, \ob_get_level());
    }

    public function testExtraStopSectionCallThrowsException(): void {
        $factory = $this->getFactory();
        $factory->startSection('foo');
        $factory->stopSection();

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $factory->stopSection(),
            'Cannot end a section without first starting one.',
        );
    }

    public function testExtraAppendSectionCallThrowsException(): void {
        $factory = $this->getFactory();
        $factory->startSection('foo');
        $factory->stopSection();

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $factory->appendSection(),
            'Cannot end a section without first starting one.',
        );
    }

    public function testAddingLoops(): void {
        $factory = $this->getFactory();

        $factory->addLoop(vec[1, 2, 3]);

        $expectedLoop =
            new LoopState(0, 0, 3, 3, true, false, false, true, 1, null);

        self::assertEquals(vec[$expectedLoop], $factory->getLoopStack());

        $factory->addLoop(vec[1, 2, 3, 4]);

        $secondExpectedLoop = new LoopState(
            0,
            0,
            4,
            4,
            true,
            false,
            false,
            true,
            2,
            $expectedLoop,
        );
        self::assertEquals(
            vec[$expectedLoop, $secondExpectedLoop],
            $factory->getLoopStack(),
        );

        $factory->popLoop();

        self::assertEquals(vec[$expectedLoop], $factory->getLoopStack());
    }

    public function testAddingLoopDoesNotCloseGenerator(): void {
        $factory = $this->getFactory();

        $generate = (): \Generator<int, vec<string>, void> ==> {
            for ($count = 0; $count < 3; $count++) {
                yield vec['a', 'b'];
            }
        };
        $data = $generate();

        $factory->addLoop($data);

        foreach ($data as $chunk) {
            self::assertEquals(vec['a', 'b'], $chunk);
        }
    }

    public function testAddingUncountableLoop(): void {
        $factory = $this->getFactory();

        $factory->addLoop('');

        self::assertEquals(
            vec[self::uncountableLoop()],
            $factory->getLoopStack(),
        );
    }

    public function testAddingLazyCollection(): void {
        $factory = $this->getFactory();

        $factory->addLoop(
            new LazyCollection((): dict<int, int> ==> {
                self::fail(
                    'LazyCollection\'s generator should not have been called',
                );
            }),
        );

        self::assertEquals(
            vec[self::uncountableLoop()],
            $factory->getLoopStack(),
        );
    }

    public function testIncrementingLoopIndices(): void {
        $factory = $this->getFactory();

        $factory->addLoop(vec[1, 2, 3, 4]);

        $factory->incrementLoopIndices();

        self::assertEquals(1, $factory->getLoopStack()[0]->iteration);
        self::assertEquals(0, $factory->getLoopStack()[0]->index);
        self::assertEquals(3, $factory->getLoopStack()[0]->remaining);
        self::assertTrue($factory->getLoopStack()[0]->odd);
        self::assertFalse($factory->getLoopStack()[0]->even);

        $factory->incrementLoopIndices();

        self::assertEquals(2, $factory->getLoopStack()[0]->iteration);
        self::assertEquals(1, $factory->getLoopStack()[0]->index);
        self::assertEquals(2, $factory->getLoopStack()[0]->remaining);
        self::assertFalse($factory->getLoopStack()[0]->odd);
        self::assertTrue($factory->getLoopStack()[0]->even);
    }

    public function testReachingEndOfLoop(): void {
        $factory = $this->getFactory();

        $factory->addLoop(vec[1, 2]);

        $factory->incrementLoopIndices();

        $factory->incrementLoopIndices();

        self::assertTrue($factory->getLoopStack()[0]->last);
    }

    public function testIncrementingLoopIndicesOfUncountable(): void {
        $factory = $this->getFactory();

        $factory->addLoop('');

        $factory->incrementLoopIndices();

        $factory->incrementLoopIndices();

        self::assertEquals(2, $factory->getLoopStack()[0]->iteration);
        self::assertEquals(1, $factory->getLoopStack()[0]->index);
        self::assertFalse($factory->getLoopStack()[0]->first);
        self::assertNull($factory->getLoopStack()[0]->remaining);
        self::assertNull($factory->getLoopStack()[0]->last);
    }

    private static function uncountableLoop(): LoopState {
        return
            new LoopState(0, 0, null, null, true, null, false, true, 1, null);
    }

    protected function getFactory(
        dict<string, string> $paths = dict[],
    ): Factory {
        return new Factory(
            new EngineResolver(),
            new ViewFactoryTestFinder($paths),
        );
    }

    private static function finder(Factory $factory): ViewFactoryTestFinder {
        return $factory->getFinder() as ViewFactoryTestFinder;
    }

    // A view of the given name, for the creator and composer tests.
    private function view(Factory $factory, string $name): View {
        return new View($factory, new ViewFactoryTestEngine(), $name, 'path');
    }

    // A factory whose views are callbacks in the given registry.
    private static function registryFactory(ViewRegistry $views): Factory {
        $resolver = new EngineResolver();
        $resolver->register('callback', () ==> new CallbackEngine($views));
        return new Factory($resolver, $views);
    }

    // Laravel's Fixtures/component.php as a callback view.
    private static function componentFactory(): Factory {
        $views = new ViewRegistry();
        $views->callback(
            'component',
            async $data ==> Str\join(
                vec[
                    \HackCompat\View\string_value(($data['title'] ?? null)),
                    \HackCompat\View\string_value(($data['slot'] ?? null)),
                    \HackCompat\View\string_value(($data['name'] ?? null)),
                    \HackCompat\View\string_value(($data['website'] ?? null)),
                ],
                ' ',
            ),
        );
        return self::registryFactory($views);
    }
}

// Finds the views it was given and records its calls.
final class ViewFactoryTestFinder implements ViewFinderInterface {
    public vec<string> $found = vec[];
    public vec<string> $extensions = vec[];

    public function __construct(private dict<string, string> $paths) {}

    public function find(string $view): string {
        $this->found[] = $view;
        $path = $this->paths[$view] ?? null;
        if ($path is null) throw new \InvalidArgumentException();
        return $path;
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

    public function addExtension(string $extension): void {
        $this->extensions[] = $extension;
    }

    public function flush(): void {}
}

final class ViewFactoryTestEngine implements Engine {
    public async function get(
        string $_path,
        dict<string, mixed> $_data = dict[],
    ): Awaitable<string> {
        return 'contents';
    }
}

// Translates "Foo" with the name "taylor" to "Bar".
final class ViewFactoryTestTranslator implements Translator {
    public function get(
        string $key,
        dict<arraykey, mixed> $replace = dict[],
        ?string $_locale = null,
    ): mixed {
        return $key === 'Foo' && $replace === dict['name' => 'taylor']
            ? 'Bar'
            : $key;
    }

    public function choice(
        string $key,
        mixed $_number,
        dict<arraykey, mixed> $_replace = dict[],
        ?string $_locale = null,
    ): string {
        return $key;
    }

    public function getLocale(): string {
        return 'en';
    }

    public function setLocale(string $_locale): void {}
}

<<__EntryPoint>>
async function laravel_view_factory_test(): Awaitable<void> {
    await (new ViewFactoryTest())->run();
}
