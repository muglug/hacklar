namespace Hacklar\Test\Laravel\Translation;

use type Hacklar\Test\Laravel\TestCase;
use type Hacklar\Test\Laravel\Translation\Fixtures\Enums\{Bar, Baz, Foo};
use type Illuminate\Contracts\Translation\Loader;
use type Illuminate\Support\Collection;
use type Illuminate\Translation\{ArrayLoader, MessageSelector, Translator};

/**
 * Port of laravel/framework tests/Translation/TranslationTranslatorTest.php.
 * Every test is ported.
 *
 * The Loader double is FakeTranslationLoader, whose canned lines per
 * (locale, group, namespace) stand in for Mockery's expects('load'); an
 * unexpected load fails the test. PHPUnit's partial Translator mocks are
 * subclasses overriding the mocked methods (StubGetTranslator,
 * ChoiceTranslator, ChoiceLocaleTranslator, GetLineCountingTranslator), and
 * the MessageSelector double is RecordingMessageSelector.
 *
 * Within ported tests: arrays are vecs and dicts; stringable() takes the
 * handled class as a type argument; Carbon, which is not ported, is
 * FakeTranslationDate; and the enum fixtures are Hack enums, whose values
 * stand in for PHP's enum cases (the unit enum's value is its name).
 *
 * testAddLinesAndMissingKeyHandling is Hack-only.
 */
final class TranslationTranslatorTest extends TestCase {
    public function testSetLocaleRejectsPathTraversal(): void {
        $t = new Translator($this->getLoader(), 'en');

        foreach (vec['../secret', '..\\secret', '..', "en\0"] as $locale) {
            self::assertThrows(
                \InvalidArgumentException::class,
                () ==> $t->setLocale($locale),
                'Invalid characters present in locale.',
            );
        }

        self::assertSame('en', $t->getLocale());
    }

    public function testHasMethodReturnsFalseWhenReturnedTranslationIsNull(
    ): void {
        $t = new StubGetTranslator($this->getLoader(), 'en', 'foo');
        self::assertFalse($t->has('foo', 'bar'));
        self::assertSame(vec[tuple('foo', dict[], 'bar', true)], $t->calls);

        $t = new StubGetTranslator($this->getLoader(), 'en', 'bar');
        self::assertTrue($t->has('foo', 'bar'));
        self::assertSame(vec[tuple('foo', dict[], 'bar', true)], $t->calls);

        $t = new StubGetTranslator($this->getLoader(), 'en', 'bar');
        self::assertTrue($t->hasForLocale('foo', 'bar'));
        self::assertSame(vec[tuple('foo', dict[], 'bar', false)], $t->calls);

        $t = new StubGetTranslator($this->getLoader(), 'en', 'foo');
        self::assertFalse($t->hasForLocale('foo', 'bar'));
        self::assertSame(vec[tuple('foo', dict[], 'bar', false)], $t->calls);

        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects('en', 'foo', '*', dict['foo' => 'bar']);
        $t = new Translator($loader, 'en');
        self::assertTrue($t->hasForLocale('foo'));

        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects('en', 'foo', '*', dict[]);
        $t = new Translator($loader, 'en');
        self::assertFalse($t->hasForLocale('foo'));
    }

    public function testGetMethodProperlyLoadsAndRetrievesItem(): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects('en', 'bar', 'foo', dict[
                'foo' => 'foo',
                'baz' => 'breeze :foo',
                'qux' => vec['tree :foo', 'breeze :foo'],
            ]);
        $t = new Translator($loader, 'en');
        self::assertEquals(
            vec['tree bar', 'breeze bar'],
            $t->get('foo::bar.qux', dict['foo' => 'bar'], 'en'),
        );
        self::assertSame(
            'breeze bar',
            $t->get('foo::bar.baz', dict['foo' => 'bar'], 'en'),
        );
        self::assertSame('foo', $t->get('foo::bar.foo'));
    }

    public function testGetMethodProperlyLoadsAndRetrievesArrayItem(): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects('en', 'bar', 'foo', dict[
                'foo' => 'foo',
                'baz' => 'breeze :foo',
                'qux' => dict[
                    0 => 'tree :foo',
                    1 => 'breeze :foo',
                    'beep' => dict['rock' => 'tree :foo'],
                ],
            ]);
        $t = new Translator($loader, 'en');
        self::assertEquals(
            dict[
                'foo' => 'foo',
                'baz' => 'breeze bar',
                'qux' => dict[
                    0 => 'tree bar',
                    1 => 'breeze bar',
                    'beep' => dict['rock' => 'tree bar'],
                ],
            ],
            $t->get('foo::bar', dict['foo' => 'bar'], 'en'),
        );
        self::assertSame(
            'breeze bar',
            $t->get('foo::bar.baz', dict['foo' => 'bar'], 'en'),
        );
        self::assertSame('foo', $t->get('foo::bar.foo'));
    }

    public function testStringMethodProperlyLoadsAndRetrievesStringItem(
    ): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects('en', 'bar', 'foo', dict['baz' => 'breeze :foo']);
        $t = new Translator($loader, 'en');
        self::assertSame(
            'breeze bar',
            $t->string('foo::bar.baz', dict['foo' => 'bar'], 'en'),
        );
    }

    public function testStringMethodThrowsExceptionForArrayItem(): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects('en', 'bar', 'foo', dict['baz' => vec['breeze']]);
        $t = new Translator($loader, 'en');

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $t->string('foo::bar.baz', dict[], 'en'),
            'Translation value for key [foo::bar.baz] must be a string, array given.',
        );
    }

    public function testArrayMethodProperlyLoadsAndRetrievesArrayItem(): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects('en', 'bar', 'foo', dict['baz' => vec['breeze :foo']]);
        $t = new Translator($loader, 'en');
        self::assertSame(
            vec['breeze bar'],
            $t->array('foo::bar.baz', dict['foo' => 'bar'], 'en'),
        );
    }

    public function testArrayMethodThrowsExceptionForStringItem(): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects('en', 'bar', 'foo', dict['baz' => 'breeze']);
        $t = new Translator($loader, 'en');

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $t->array('foo::bar.baz', dict[], 'en'),
            'Translation value for key [foo::bar.baz] must be an array, string given.',
        );
    }

    public function testGetMethodForNonExistingReturnsSameKey(): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects('en', 'bar', 'foo', dict[
                'foo' => 'foo',
                'baz' => 'breeze :foo',
                'qux' => vec['tree :foo', 'breeze :foo'],
            ])
            ->expects('en', 'unknown', 'foo', dict[]);
        $t = new Translator($loader, 'en');
        self::assertSame(
            'foo::unknown',
            $t->get('foo::unknown', dict['foo' => 'bar'], 'en'),
        );
        self::assertSame(
            'foo::bar.unknown',
            $t->get('foo::bar.unknown', dict['foo' => 'bar'], 'en'),
        );
        self::assertSame('foo::unknown.bar', $t->get('foo::unknown.bar'));
    }

    public function testTransMethodProperlyLoadsAndRetrievesItemWithHTMLInTheMessage(
    ): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects('en', 'foo', '*', dict['bar' => 'breeze <p>test</p>']);
        $t = new Translator($loader, 'en');
        self::assertSame(
            'breeze <p>test</p>',
            $t->get('foo.bar', dict[], 'en'),
        );
    }

    public function testGetMethodProperlyLoadsAndRetrievesItemWithCapitalization(
    ): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects(
                'en',
                'bar',
                'foo',
                dict['foo' => 'foo', 'baz' => 'breeze :0 :Foo :BAR'],
            );
        $t = new Translator($loader, 'en');
        self::assertSame(
            'breeze john Bar FOO',
            $t->get(
                'foo::bar.baz',
                dict[0 => 'john', 'foo' => 'bar', 'bar' => 'foo'],
                'en',
            ),
        );
        self::assertSame('foo', $t->get('foo::bar.foo'));
    }

    public function testGetMethodProperlyLoadsAndRetrievesItemWithLongestReplacementsFirst(
    ): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects(
                'en',
                'bar',
                'foo',
                dict['foo' => 'foo', 'baz' => 'breeze :foo :foobar'],
            );
        $t = new Translator($loader, 'en');
        self::assertSame(
            'breeze bar taylor',
            $t->get(
                'foo::bar.baz',
                dict['foo' => 'bar', 'foobar' => 'taylor'],
                'en',
            ),
        );
        self::assertSame(
            'breeze foo bar baz taylor',
            $t->get(
                'foo::bar.baz',
                dict['foo' => 'foo bar baz', 'foobar' => 'taylor'],
                'en',
            ),
        );
        self::assertSame('foo', $t->get('foo::bar.foo'));
    }

    public function testGetMethodProperlyLoadsAndRetrievesItemForFallback(
    ): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects('en', 'bar', 'foo', dict[])
            ->expects(
                'lv',
                'bar',
                'foo',
                dict['foo' => 'foo', 'baz' => 'breeze :foo'],
            );
        $t = new Translator($loader, 'en');
        $t->setFallback('lv');
        self::assertSame(
            'breeze bar',
            $t->get('foo::bar.baz', dict['foo' => 'bar'], 'en'),
        );
        self::assertSame('foo', $t->get('foo::bar.foo'));
    }

    public function testGetDoesNotCallGetLineTwiceForMissingKeyWhenLocaleMatchesFallback(
    ): void {
        $loader = $this->getLoader()->expects('en', '*', '*', dict[]);
        $t = new GetLineCountingTranslator($loader, 'en');
        $t->setFallback('en');

        $t->get('messages.test', dict[], 'en');

        self::assertSame(
            vec[tuple('*', 'messages', 'en', 'test', dict[])],
            $t->calls,
        );
    }

    public function testGetMethodProperlyLoadsAndRetrievesItemForGlobalNamespace(
    ): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects('en', 'foo', '*', dict['bar' => 'breeze :foo']);
        $t = new Translator($loader, 'en');
        self::assertSame(
            'breeze bar',
            $t->get('foo.bar', dict['foo' => 'bar']),
        );
    }

    public function testChoiceMethodProperlyLoadsAndRetrievesItemForAnInt(
    ): void {
        $t = new ChoiceTranslator($this->getLoader(), 'en', 'line', 'en');
        $selector = new RecordingMessageSelector('choiced');
        $t->setSelector($selector);

        $t->choice('foo', 10, dict[0 => 'replace']);

        self::assertSame(vec[tuple('foo', dict[], 'en')], $t->gets);
        self::assertSame(vec[tuple('foo', null)], $t->localesForChoice);
        self::assertSame(vec[tuple('line', 10, 'en')], $selector->calls);
    }

    public function testChoiceMethodProperlyLoadsAndRetrievesItemForAFloat(
    ): void {
        $t = new ChoiceTranslator($this->getLoader(), 'en', 'line', 'en');
        $selector = new RecordingMessageSelector('choiced');
        $t->setSelector($selector);

        $t->choice('foo', 1.2, dict[0 => 'replace']);

        self::assertSame(vec[tuple('foo', dict[], 'en')], $t->gets);
        self::assertSame(vec[tuple('foo', null)], $t->localesForChoice);
        self::assertSame(vec[tuple('line', 1.2, 'en')], $selector->calls);
    }

    public function testChoiceMethodProperlyCountsCollectionsAndLoadsAndRetrievesItem(
    ): void {
        $selector = new RecordingMessageSelector('choiced');
        $t = new ChoiceTranslator($this->getLoader(), 'en', 'line', 'en');
        $t->setSelector($selector);

        $values = vec['foo', 'bar', 'baz'];
        $t->choice('foo', $values, dict[0 => 'replace']);

        $values = new Collection(vec['foo', 'bar', 'baz']);
        $t->choice('foo', $values, dict[0 => 'replace']);

        self::assertCount(2, $t->gets);
        self::assertCount(2, $t->localesForChoice);
        self::assertSame(
            vec[tuple('line', 3, 'en'), tuple('line', 3, 'en')],
            $selector->calls,
        );
    }

    public function testChoiceMethodProperlySelectsLocaleForChoose(): void {
        $t = new ChoiceLocaleTranslator($this->getLoader(), 'cs', 'line');
        $t->setFallback('en');
        $selector = new RecordingMessageSelector('choiced');
        $t->setSelector($selector);

        $t->choice('foo', 10, dict[0 => 'replace']);

        self::assertSame(vec[tuple('foo', dict[], 'en')], $t->gets);
        self::assertSame(vec[tuple('foo', 'cs')], $t->hasForLocaleCalls);
        self::assertSame(vec[tuple('line', 10, 'en')], $selector->calls);
    }

    public function testChoiceMethodProperlyUsesCustomCountReplacement(): void {
        $t = new ChoiceTranslator(
            $this->getLoader(),
            'en',
            '{1} :count foos|[2,*] :count foos',
            'en',
        );
        $selector = new RecordingMessageSelector(':count foos');
        $t->setSelector($selector);

        self::assertSame(
            '1,234 foos',
            $t->choice(':count foos', 1234, dict['count' => '1,234']),
        );
        self::assertSame(vec[tuple(':count foos', dict[], 'en')], $t->gets);
        self::assertSame(vec[tuple(':count foos', null)], $t->localesForChoice);
        self::assertSame(
            vec[tuple('{1} :count foos|[2,*] :count foos', 1234, 'en')],
            $selector->calls,
        );
    }

    public function testGetJson(): void {
        $loader =
            $this->getLoader()->expects('en', '*', '*', dict['foo' => 'one']);
        $t = new Translator($loader, 'en');
        self::assertSame('one', $t->get('foo'));
    }

    public function testGetJsonReplaces(): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict['foo :i:c :u' => 'bar :i:c :u']);
        $t = new Translator($loader, 'en');
        self::assertSame(
            'bar onetwo three',
            $t->get(
                'foo :i:c :u',
                dict['i' => 'one', 'c' => 'two', 'u' => 'three'],
            ),
        );
    }

    public function testGetJsonHasAtomicReplacements(): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict['Hello :foo!' => 'Hello :foo!']);
        $t = new Translator($loader, 'en');
        self::assertSame(
            'Hello baz:bar!',
            $t->get('Hello :foo!', dict['foo' => 'baz:bar', 'bar' => 'abcdef']),
        );
    }

    public function testGetJsonReplacesForAssociativeInput(): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict['foo :i :c' => 'bar :i :c']);
        $t = new Translator($loader, 'en');
        self::assertSame(
            'bar eye see',
            $t->get('foo :i :c', dict['i' => 'eye', 'c' => 'see']),
        );
    }

    public function testGetJsonPreservesOrder(): void {
        $loader = $this->getLoader()->expects(
            'en',
            '*',
            '*',
            dict['to :name I give :greeting' => ':greeting :name'],
        );
        $t = new Translator($loader, 'en');
        self::assertSame(
            'Greetings David',
            $t->get(
                'to :name I give :greeting',
                dict['name' => 'David', 'greeting' => 'Greetings'],
            ),
        );
    }

    public function testGetJsonForNonExistingJsonKeyLooksForRegularKeys(
    ): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects('en', 'foo', '*', dict['bar' => 'one']);
        $t = new Translator($loader, 'en');
        self::assertSame('one', $t->get('foo.bar'));
    }

    public function testGetJsonForNonExistingJsonKeyLooksForRegularKeysAndReplace(
    ): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects('en', 'foo', '*', dict['bar' => 'one :message']);
        $t = new Translator($loader, 'en');
        self::assertSame(
            'one two',
            $t->get('foo.bar', dict['message' => 'two']),
        );
    }

    public function testGetJsonForNonExistingReturnsSameKey(): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects('en', 'Foo that bar', '*', dict[]);
        $t = new Translator($loader, 'en');
        self::assertSame('Foo that bar', $t->get('Foo that bar'));
    }

    public function testGetJsonForNonExistingReturnsSameKeyAndReplaces(): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects('en', 'foo :message', '*', dict[]);
        $t = new Translator($loader, 'en');
        self::assertSame(
            'foo baz',
            $t->get('foo :message', dict['message' => 'baz']),
        );
    }

    public function testEmptyFallbacks(): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects('en', 'foo :message', '*', dict[]);
        $t = new Translator($loader, 'en');
        self::assertSame(
            'foo ',
            $t->get('foo :message', dict['message' => null]),
        );
    }

    public function testGetJsonReplacesWithStringable(): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict['test' => 'the date is :date']);
        $t = new Translator($loader, 'en');

        $date = new FakeTranslationDate(0);

        self::assertSame(
            'the date is 1970-01-01 00:00:00',
            $t->get('test', dict['date' => $date]),
        );

        $t->stringable<FakeTranslationDate>(
            (FakeTranslationDate $carbon) ==> $carbon->format('jS M Y'),
        );
        self::assertSame(
            'the date is 1st Jan 1970',
            $t->get('test', dict['date' => $date]),
        );
    }

    public function testGetJsonReplacesWithEnums(): void {
        $loader = $this->getLoader()->expects('en', '*', '*', dict[
            'string_backed_enum' => 'Laravel 12 was released in :month 2025',
            'int_backed_enum' => 'Stay tuned for Laravel v:version',
            'unit_enum' =>
                ':person gets excited about every new Laravel release',
        ]);
        $t = new Translator($loader, 'en');

        self::assertSame(
            'Laravel 12 was released in February 2025',
            $t->get('string_backed_enum', dict['month' => Baz::February]),
        );

        self::assertSame(
            'Stay tuned for Laravel v13',
            $t->get('int_backed_enum', dict['version' => Bar::Thirteen]),
        );

        self::assertSame(
            'Hosni gets excited about every new Laravel release',
            $t->get('unit_enum', dict['person' => Foo::Hosni]),
        );
    }

    public function testTagReplacements(): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects(
                'en',
                'We have some nice <docs-link>documentation</docs-link>',
                '*',
                dict[],
            );
        $t = new Translator($loader, 'en');

        self::assertSame(
            'We have some nice <a href="https://laravel.com/docs">documentation</a>',
            $t->get(
                'We have some nice <docs-link>documentation</docs-link>',
                dict[
                    'docs-link' => (string $children) ==>
                        '<a href="https://laravel.com/docs">'.$children.'</a>',
                ],
            ),
        );
    }

    public function testTagReplacementsHandleMultipleOfSameTag(): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects(
                'en',
                '<bold-this>bold</bold-this> something else <bold-this>also bold</bold-this>',
                '*',
                dict[],
            );
        $t = new Translator($loader, 'en');

        self::assertSame(
            '<b>bold</b> something else <b>also bold</b>',
            $t->get(
                '<bold-this>bold</bold-this> something else <bold-this>also bold</bold-this>',
                dict[
                    'bold-this' => (string $children) ==>
                        '<b>'.$children.'</b>',
                ],
            ),
        );
    }

    public function testDetermineLocalesUsingMethod(): void {
        $loader = $this->getLoader()
            ->expects('en', '*', '*', dict[])
            ->expects('en', 'foo', '*', dict[])
            ->expects('lz', 'foo', '*', dict[]);
        $t = new Translator($loader, 'en');
        $t->determineLocalesUsing((vec<string> $locales) ==> {
            self::assertSame(vec['en'], $locales);

            return vec['en', 'lz'];
        });
        self::assertSame('foo', $t->get('foo'));
    }

    public function testAddLinesAndMissingKeyHandling(): void {
        $t = new Translator(new ArrayLoader(), 'en');
        $t->addLines(dict['messages.welcome' => 'Hi :name'], 'en');
        self::assertSame(
            'Hi Taylor',
            $t->get('messages.welcome', dict['name' => 'Taylor']),
        );
        self::assertTrue($t->has('messages.welcome'));

        $t->handleMissingKeysUsing(
            ($key, $_replace, $_locale, $_fallback) ==> 'missing:'.$key,
        );
        self::assertSame('missing:messages.absent', $t->get('messages.absent'));
        self::assertFalse($t->has('messages.absent'));

        self::assertThrows(
            \BadMethodCallException::class,
            () ==> $t->addPath('/lang'),
        );
    }

    private function getLoader(): FakeTranslationLoader {
        return new FakeTranslationLoader();
    }
}

// Mockery's Loader double: canned lines per (locale, group, namespace).
final class FakeTranslationLoader implements Loader {
    private dict<string, dict<arraykey, mixed>> $lines = dict[];

    public function expects(
        string $locale,
        string $group,
        string $namespace,
        dict<arraykey, mixed> $lines,
    ): this {
        $this->lines[$locale.'|'.$group.'|'.$namespace] = $lines;
        return $this;
    }

    public function load(
        string $locale,
        string $group,
        ?string $namespace = null,
    ): dict<arraykey, mixed> {
        $key = $locale.'|'.$group.'|'.($namespace ?? 'null');
        $lines = $this->lines[$key] ?? null;
        if ($lines is null) {
            throw new \Exception('Unexpected load('.$key.')');
        }
        return $lines;
    }

    public function addNamespace(string $_namespace, string $_hint): void {}

    public function addJsonPath(string $_path): void {}

    public function namespaces(): dict<string, string> {
        return dict[];
    }
}

// A partial mock of get().
final class StubGetTranslator extends Translator {
    public vec<(string, dict<arraykey, mixed>, ?string, bool)> $calls = vec[];

    public function __construct(
        Loader $loader,
        string $locale,
        private mixed $returns,
    ) {
        parent::__construct($loader, $locale);
    }

    <<__Override>>
    public function get(
        string $key,
        dict<arraykey, mixed> $replace = dict[],
        ?string $locale = null,
        bool $fallback = true,
    ): mixed {
        $this->calls[] = tuple($key, $replace, $locale, $fallback);
        return $this->returns;
    }
}

// A partial mock of get() and localeForChoice().
final class ChoiceTranslator extends Translator {
    public vec<(string, dict<arraykey, mixed>, ?string)> $gets = vec[];
    public vec<(string, ?string)> $localesForChoice = vec[];

    public function __construct(
        Loader $loader,
        string $locale,
        private string $line,
        private string $choiceLocale,
    ) {
        parent::__construct($loader, $locale);
    }

    <<__Override>>
    public function get(
        string $key,
        dict<arraykey, mixed> $replace = dict[],
        ?string $locale = null,
        bool $_fallback = true,
    ): mixed {
        $this->gets[] = tuple($key, $replace, $locale);
        return $this->line;
    }

    <<__Override>>
    protected function localeForChoice(string $key, ?string $locale): ?string {
        $this->localesForChoice[] = tuple($key, $locale);
        return $this->choiceLocale;
    }
}

// A partial mock of get() and hasForLocale().
final class ChoiceLocaleTranslator extends Translator {
    public vec<(string, dict<arraykey, mixed>, ?string)> $gets = vec[];
    public vec<(string, ?string)> $hasForLocaleCalls = vec[];

    public function __construct(
        Loader $loader,
        string $locale,
        private string $line,
    ) {
        parent::__construct($loader, $locale);
    }

    <<__Override>>
    public function get(
        string $key,
        dict<arraykey, mixed> $replace = dict[],
        ?string $locale = null,
        bool $_fallback = true,
    ): mixed {
        $this->gets[] = tuple($key, $replace, $locale);
        return $this->line;
    }

    <<__Override>>
    public function hasForLocale(string $key, ?string $locale = null): bool {
        $this->hasForLocaleCalls[] = tuple($key, $locale);
        return false;
    }
}

// A partial mock of getLine() that finds nothing.
final class GetLineCountingTranslator extends Translator {
    public vec<(string, string, string, ?string, dict<arraykey, mixed>)>
        $calls = vec[];

    <<__Override>>
    protected function getLine(
        string $namespace,
        string $group,
        string $locale,
        ?string $item,
        dict<arraykey, mixed> $replace,
    ): mixed {
        $this->calls[] = tuple($namespace, $group, $locale, $item, $replace);
        return null;
    }
}

// The MessageSelector double.
final class RecordingMessageSelector extends MessageSelector {
    public vec<(string, \HackCompat\Scalar, string)> $calls = vec[];

    public function __construct(private string $returns) {}

    <<__Override>>
    public function choose(
        string $line,
        \HackCompat\Scalar $number,
        string $locale,
    ): string {
        $this->calls[] = tuple($line, $number, $locale);
        return $this->returns;
    }
}

// Carbon's stand-in: a stringable date.
final class FakeTranslationDate implements \StringishObject {
    public function __construct(private int $timestamp) {}

    public function format(string $format): string {
        return (string)\gmdate($format, $this->timestamp);
    }

    public function __toString(): string {
        return $this->format('Y-m-d H:i:s');
    }
}

<<__EntryPoint>>
async function laravel_translation_translator_test(): Awaitable<void> {
    await (new TranslationTranslatorTest())->run();
}
