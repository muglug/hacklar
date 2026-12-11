namespace Hacklar\Test\Laravel\View;

use namespace HH\Lib\Dict;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\HtmlString;
use type Illuminate\Support\Traits\DataKeys;
use type Illuminate\View\ComponentAttributeBag;

/**
 * Port of laravel/framework tests/View/ViewComponentAttributeBagTest.php;
 * the shared assertions, and what they leave out, are in
 * Support\Concerns\TestsInteractsWithDataContract.
 *
 * (string) casts are __toString() calls, $bag(...) is invoke() and
 * $bag['class'] is offsetGet('class'), as Hack cannot cast, call or index
 * an object. Hack's bag keeps Laravel's bag-returning only() and except(),
 * so it cannot implement the contract's interface (whose only() and
 * except() return dicts); arrayToDataFactory() returns
 * ComponentAttributeBagData, which uses the trait over a bag's all() and
 * get() as Laravel's bag does. The bag's own InteractsWithData methods are
 * checked by testNullValues and testAttributeRetrievalUsingDotNotation.
 * Laravel's Stringable is a Hack Stringable here too. assertIsArray is
 * covered by toArray()'s dict return type.
 *
 * Nothing is left out.
 */
final class ViewComponentAttributeBagTest extends TestCase {
    use \Hacklar\Test\Laravel\Support\Concerns\TestsInteractsWithDataContract;

    public function testAttributeRetrieval(): void {
        $bag = new ComponentAttributeBag(
            dict['class' => 'font-bold', 'name' => 'test'],
        );

        self::assertSame(
            'class="font-bold"',
            $bag->whereStartsWith('class')->__toString(),
        );
        self::assertSame(
            'font-bold',
            (string)$bag->whereStartsWith('class')->first(),
        );
        self::assertSame(
            'name="test"',
            $bag->whereDoesntStartWith('class')->__toString(),
        );
        self::assertSame(
            'test',
            (string)$bag->whereDoesntStartWith('class')->first(),
        );
        self::assertSame(
            'class="mt-4 font-bold" name="test"',
            $bag->merge(dict['class' => 'mt-4'])->__toString(),
        );
        self::assertSame(
            'class="mt-4 font-bold" name="test"',
            $bag->merge(dict['class' => 'mt-4', 'name' => 'foo'])->__toString(),
        );
        self::assertSame(
            'class="mt-4 font-bold" id="bar" name="test"',
            $bag->merge(dict['class' => 'mt-4', 'id' => 'bar'])->__toString(),
        );
        self::assertSame(
            'class="mt-4 font-bold" name="test"',
            $bag->invoke(dict['class' => 'mt-4'])->toHtml(),
        );
        self::assertSame(
            'class="mt-4 font-bold"',
            $bag->only('class')->merge(dict['class' => 'mt-4'])->__toString(),
        );
        self::assertSame(
            'name="test" class="font-bold"',
            $bag->merge(dict['name' => 'default'])->__toString(),
        );
        self::assertSame(
            'class="font-bold" name="test"',
            $bag->merge(dict[])->__toString(),
        );
        self::assertSame(
            'class="mt-4 font-bold"',
            $bag->merge(dict['class' => 'mt-4'])->only('class')->__toString(),
        );
        self::assertSame(
            'class="mt-4 font-bold"',
            $bag->only('class')->invoke(dict['class' => 'mt-4'])->toHtml(),
        );
        self::assertSame('font-bold', $bag->get('class'));
        self::assertSame('bar', $bag->get('foo', 'bar'));
        self::assertSame('font-bold', $bag->offsetGet('class'));
        self::assertSame(
            'class="mt-4 font-bold" name="test"',
            $bag->class('mt-4')->__toString(),
        );
        self::assertSame(
            'class="mt-4 font-bold" name="test"',
            $bag->class(vec['mt-4'])->__toString(),
        );
        self::assertSame(
            'class="mt-4 ml-2 font-bold" name="test"',
            $bag->class(dict[0 => 'mt-4', 'ml-2' => true, 'mr-2' => false])
                ->__toString(),
        );

        $bag = new ComponentAttributeBag(dict[
            'class' => 'font-bold',
            'name' => 'test',
            'style' => 'margin-top: 10px',
        ]);
        self::assertSame(
            'class="mt-4 ml-2 font-bold" style="margin-top: 10px;" name="test"',
            $bag->class(dict[0 => 'mt-4', 'ml-2' => true, 'mr-2' => false])
                ->__toString(),
        );
        self::assertSame(
            'style="margin-top: 4px; margin-left: 10px; margin-top: 10px;" class="font-bold" name="test"',
            $bag->style(vec['margin-top: 4px', 'margin-left: 10px;'])
                ->__toString(),
        );

        $bag = new ComponentAttributeBag(dict[
            'class' => 'font-bold',
            'name' => 'test',
            'style' => 'margin-top: 10px; font-weight: bold',
        ]);
        self::assertSame(
            'class="mt-4 ml-2 font-bold" style="margin-top: 10px; font-weight: bold;" name="test"',
            $bag->class(dict[0 => 'mt-4', 'ml-2' => true, 'mr-2' => false])
                ->__toString(),
        );
        self::assertSame(
            'style="margin-top: 4px; margin-left: 10px; margin-top: 10px; font-weight: bold;" class="font-bold" name="test"',
            $bag->style(vec['margin-top: 4px', 'margin-left: 10px;'])
                ->__toString(),
        );

        $bag = new ComponentAttributeBag(dict[]);

        self::assertSame(
            'class="mt-4"',
            $bag->merge(dict['class' => 'mt-4'])->__toString(),
        );

        $bag = new ComponentAttributeBag(dict[
            'test-string' => 'ok',
            'test-null' => null,
            'test-false' => false,
            'test-true' => true,
            'test-0' => 0,
            'test-0-string' => '0',
            'test-empty-string' => '',
        ]);

        self::assertSame(
            'test-string="ok" test-true="test-true" test-0="0" test-0-string="0" test-empty-string=""',
            $bag->__toString(),
        );
        self::assertSame(
            'test-string="ok" test-true="test-true" test-0="0" test-0-string="0" test-empty-string=""',
            $bag->merge()->__toString(),
        );

        $bag = (new ComponentAttributeBag())
            ->merge(dict[
                'test-escaped' => '<tag attr="attr">',
            ]);

        self::assertSame(
            'test-escaped="&lt;tag attr=&quot;attr&quot;&gt;"',
            $bag->__toString(),
        );

        $bag = (new ComponentAttributeBag())
            ->merge(dict[
                'test-string' => 'ok',
                'test-null' => null,
                'test-false' => false,
                'test-true' => true,
                'test-0' => 0,
                'test-0-string' => '0',
                'test-empty-string' => '',
            ]);

        self::assertSame(
            'test-string="ok" test-true="test-true" test-0="0" test-0-string="0" test-empty-string=""',
            $bag->__toString(),
        );

        $bag = (new ComponentAttributeBag())
            ->merge(dict[
                'test-extract-1' => 'extracted-1',
                'test-extract-2' => 'extracted-2',
                'test-discard-1' => 'discarded-1',
                'test-discard-2' => 'discarded-2',
            ]);

        self::assertSame(
            'test-extract-1="extracted-1" test-extract-2="extracted-2"',
            $bag->exceptProps(dict[
                0 => 'test-discard-1',
                'test-discard-2' => 'defaultValue',
            ])
                ->__toString(),
        );

        $bag = (new ComponentAttributeBag())
            ->merge(dict[
                'test-extract-1' => 'extracted-1',
                'test-extract-2' => 'extracted-2',
                'test-discard-1' => 'discarded-1',
                'test-discard-2' => 'discarded-2',
            ]);

        self::assertSame(
            'test-extract-1="extracted-1" test-extract-2="extracted-2"',
            $bag->onlyProps(dict[
                0 => 'test-extract-1',
                'test-extract-2' => 'defaultValue',
            ])
                ->__toString(),
        );
    }

    public function testOnly(): void {
        $bag = new ComponentAttributeBag(
            dict['class' => 'font-bold', 'name' => 'test', 'id' => 'my-id'],
        );

        self::assertInstanceOf(
            ComponentAttributeBag::class,
            $bag->only('class'),
        );
        self::assertSame(
            'class="font-bold"',
            $bag->only('class')->__toString(),
        );
        self::assertSame(
            'class="font-bold" name="test"',
            $bag->only(vec['class', 'name'])->__toString(),
        );
        self::assertSame('', $bag->only('missing')->__toString());
        self::assertSame(
            'name="test"',
            $bag->only(vec['name', 'missing'])->__toString(),
        );
        self::assertSame(
            'class="font-bold" name="test" id="my-id"',
            $bag->only(null)->__toString(),
        );
        self::assertSame(dict['class' => 'font-bold'], $bag->all('class'));
    }

    public function testExcept(): void {
        $bag = new ComponentAttributeBag(
            dict['class' => 'font-bold', 'name' => 'test', 'id' => 'my-id'],
        );

        self::assertInstanceOf(
            ComponentAttributeBag::class,
            $bag->except('class'),
        );
        self::assertSame(
            'name="test" id="my-id"',
            $bag->except('class')->__toString(),
        );
        self::assertSame(
            'id="my-id"',
            $bag->except(vec['class', 'name'])->__toString(),
        );
        self::assertSame(
            'class="font-bold" name="test" id="my-id"',
            $bag->except('missing')->__toString(),
        );
        self::assertSame(
            'class="font-bold" id="my-id"',
            $bag->except(vec['name', 'missing'])->__toString(),
        );
        self::assertSame(
            'class="font-bold" name="test" id="my-id"',
            $bag->except(null)->__toString(),
        );
    }

    public function testHas(): void {
        $this->assertDataHasContract();
    }

    public function testHasAny(): void {
        $this->assertDataHasAnyContract();
    }

    public function testWhenEnum(): void {
        $this->assertDataWhenEnumContract();
    }

    public function testMissing(): void {
        $this->assertDataMissingContract();
    }

    public function testStr(): void {
        $this->assertDataStrContract();
    }

    public function testClamp(): void {
        $this->assertDataClampContract();
    }

    public function testDate(): void {
        $this->assertDataDateContract();
    }

    public function testInterval(): void {
        $this->assertDataIntervalContract();
    }

    public function testUuid(): void {
        $this->assertDataUuidContract();
    }

    public function testUlid(): void {
        $this->assertDataUlidContract();
    }

    public function testEnum(): void {
        $this->assertDataEnumContract();
    }

    public function testEnums(): void {
        $this->assertDataEnumsContract();
    }

    public function testArray(): void {
        $this->assertDataArrayContract();
        $this->assertDataArrayArrayableContract();
    }

    public function testCollect(): void {
        $this->assertDataCollectContract();
    }

    public function testNullValues(): void {
        $this->assertDataNullValuesContract();

        $bag = new ComponentAttributeBag(dict['city' => null]);

        self::assertSame(
            'default',
            $bag->string('city', 'default')->toString(),
        );
        self::assertTrue($bag->boolean('city', true));
        self::assertSame(42, $bag->integer('city', 42));
        self::assertSame(4.2, $bag->float('city', 4.2));
    }

    public function testMergeTerminatesDefaultStyleWithSemicolon(): void {
        $bag = new ComponentAttributeBag(dict['style' => 'color: blue']);

        // The default style value is not terminated with a semicolon, so one
        // should be added to keep the resulting declaration list valid.
        self::assertSame(
            'style="font-weight: bold; color: blue;"',
            $bag->merge(dict['style' => 'font-weight: bold'])->__toString(),
        );

        $bag = new ComponentAttributeBag(dict['style' => 'color: blue']);

        // A default style value that already ends with a semicolon must not gain a second one.
        self::assertSame(
            'style="font-weight: bold; color: blue;"',
            $bag->merge(dict['style' => 'font-weight: bold;'])->__toString(),
        );

        // When no default style is provided the existing value should be returned untouched.
        $bag = new ComponentAttributeBag(dict['style' => 'color: blue']);

        self::assertSame(
            'style="color: blue;"',
            $bag->merge(dict[])->__toString(),
        );
    }

    public function testAttributeRetrievalUsingDotNotation(): void {
        $bag = new ComponentAttributeBag(dict[
            'data.config' => 'value1',
            'x-on:click.prevent' => 'handler',
            'wire:model.lazy' => 'username',
            '@submit.prevent' => 'submitForm',
            'wire:model.debounce.500ms' => 'search',
        ]);

        self::assertFalse($bag->has('data'));
        self::assertFalse($bag->has('wire:model.debounce'));

        self::assertTrue($bag->has('data.config'));
        self::assertTrue($bag->has('x-on:click.prevent'));
        self::assertTrue($bag->has('wire:model.lazy'));
        self::assertTrue($bag->has('@submit.prevent'));
        self::assertTrue($bag->has('wire:model.debounce.500ms'));

        self::assertSame('value1', $bag->get('data.config'));
        self::assertSame('handler', $bag->get('x-on:click.prevent'));
        self::assertSame('username', $bag->get('wire:model.lazy'));
        self::assertSame('submitForm', $bag->get('@submit.prevent'));
        self::assertSame('search', $bag->get('wire:model.debounce.500ms'));
    }

    public function testItMakesAnExceptionForAlpineXdata(): void {
        $bag = new ComponentAttributeBag(dict[
            'required' => true,
            'x-data' => true,
        ]);

        self::assertSame('required="required" x-data=""', $bag->__toString());
    }

    public function testItMakesAnExceptionForLivewireWireAttributes(): void {
        $bag = new ComponentAttributeBag(dict[
            'wire:loading' => true,
            'wire:loading.remove' => true,
            'wire:poll' => true,
        ]);

        self::assertSame(
            'wire:loading="" wire:loading.remove="" wire:poll=""',
            $bag->__toString(),
        );
    }

    public function testAttributeIsEmpty(): void {
        $bag = new ComponentAttributeBag(dict[]);

        self::assertTrue($bag->isEmpty());
    }

    public function testAttributeIsNotEmpty(): void {
        $bag = new ComponentAttributeBag(dict['name' => 'test']);

        self::assertTrue($bag->isNotEmpty());
    }

    public function testAttributeIsArray(): void {
        $bag = new ComponentAttributeBag(dict[
            'name' => 'test',
            'class' => 'font-bold',
        ]);

        self::assertEquals(
            dict['name' => 'test', 'class' => 'font-bold'],
            $bag->toArray(),
        );
    }

    public function testFilled(): void {
        $this->assertDataFilledContract();
    }

    public function testIsNotFilled(): void {
        $this->assertDataIsNotFilledContract();
    }

    public function testAnyFilled(): void {
        $this->assertDataAnyFilledContract();
    }

    public function testWhenFilled(): void {
        $this->assertDataWhenFilledContract();
    }

    public function testWhenHas(): void {
        $this->assertDataWhenHasContract();
    }

    public function testWhenMissing(): void {
        $this->assertDataWhenMissingContract();
    }

    public function testString(): void {
        $this->assertDataStringContract();
        $this->assertDataStringStrictContract();
    }

    public function testBoolean(): void {
        $this->assertDataBooleanContract();
        $this->assertDataBooleanStrictContract();
        $this->assertDataBooleanStrictNativeValuesContract();
    }

    public function testInteger(): void {
        $this->assertDataIntegerContract();
        $this->assertDataIntegerStrictContract();
    }

    public function testFloat(): void {
        $this->assertDataFloatContract();
        $this->assertDataFloatStrictContract();
    }

    public function testExists(): void {
        $this->assertDataExistsContract();
    }

    protected static function arrayToDataFactory(
        dict<arraykey, mixed> $data,
    ): ComponentAttributeBagData {
        return new ComponentAttributeBagData(new ComponentAttributeBag(
            Dict\map_keys($data, $key ==> (string)$key),
        ));
    }

    public function testStringableAttributesAreEscaped(): void {
        $xssPayload = 'x" onmouseover=alert(1) data-x="';

        // Plain strings are escaped
        $bag = new ComponentAttributeBag();
        $bag = $bag->merge(dict['title' => $xssPayload]);
        self::assertSame(
            'title="x&quot; onmouseover=alert(1) data-x=&quot;"',
            $bag->__toString(),
        );

        // Stringable objects should also be escaped
        $bag = new ComponentAttributeBag();
        $bag = $bag->merge(dict[
            'title' => new \Illuminate\Support\Stringable($xssPayload),
        ]);
        self::assertSame(
            'title="x&quot; onmouseover=alert(1) data-x=&quot;"',
            $bag->__toString(),
        );
    }

    public function testHtmlableAttributesAreNotEscaped(): void {
        // Htmlable objects should not be escaped
        $bag = new ComponentAttributeBag();
        $bag = $bag->merge(dict['title' => new HtmlString('<em>safe</em>')]);
        self::assertSame('title="<em>safe</em>"', $bag->__toString());
    }

    public function testStringableAttributesInPrependsAreEscaped(): void {
        $xssPayload = 'x" onmouseover=alert(1) data-x="';

        $bag = new ComponentAttributeBag(dict['class' => 'bar']);
        $bag = $bag->merge(dict[
            'class' =>
                $bag->prepends(new \Illuminate\Support\Stringable($xssPayload)),
        ]);
        self::assertStringContainsString(
            'x&quot; onmouseover=alert(1) data-x=&quot;',
            $bag->__toString(),
        );
    }

    public function testPrependsAreEscapedWhenAttributeIsNotPresent(): void {
        $xssPayload = 'x" onmouseover=alert(1) data-x="';

        $bag = new ComponentAttributeBag();
        self::assertSame(
            'class="x&quot; onmouseover=alert(1) data-x=&quot;"',
            $bag->merge(dict['class' => $bag->prepends($xssPayload)])
                ->__toString(),
        );
        self::assertSame(
            'data-foo="x&quot; onmouseover=alert(1) data-x=&quot;"',
            $bag->merge(dict['data-foo' => $bag->prepends($xssPayload)])
                ->__toString(),
        );
        self::assertSame(
            'data-foo="x&quot; onmouseover=alert(1) data-x=&quot;"',
            $bag->merge(dict[
                'data-foo' => $bag->prepends(
                    new \Illuminate\Support\Stringable($xssPayload),
                ),
            ])
                ->__toString(),
        );
        self::assertSame(
            'data-foo="<em>safe</em>"',
            $bag->merge(dict[
                'data-foo' => $bag->prepends(new HtmlString('<em>safe</em>')),
            ])
                ->__toString(),
        );
        self::assertSame(
            'data-foo="<em>raw</em>"',
            $bag->merge(
                dict['data-foo' => $bag->prepends('<em>raw</em>')],
                false,
            )
                ->__toString(),
        );
    }

    public function testHtmlableAttributesInPrependsAreNotEscaped(): void {
        $bag = new ComponentAttributeBag(dict['class' => 'bar']);
        $bag = $bag->merge(dict[
            'class' => $bag->prepends(new HtmlString('<em>safe</em>')),
        ]);
        self::assertStringContainsString('<em>safe</em>', $bag->__toString());
    }
}

/**
 * InteractsWithData over a bag's all() and get(), as Laravel's bag uses
 * the trait, for the shared contract assertions.
 */
final class ComponentAttributeBagData
    implements \HackCompat\Support\InteractsWithData {
    use \Illuminate\Support\Traits\InteractsWithData;

    public function __construct(private ComponentAttributeBag $bag) {}

    <<__Override>>
    public function all(
        ?DataKeys $keys = null,
        arraykey ...$more
    ): dict<arraykey, mixed> {
        return $keys is null || $keys === vec[]
            ? $this->bag->all()
            : self::selectInputPaths($this->bag->all(), $keys, $more);
    }

    <<__Override>>
    protected function data(
        ?arraykey $key = null,
        mixed $default = null,
    ): mixed {
        return
            $key is null ? $this->bag->all() : $this->bag->get($key, $default);
    }
}

<<__EntryPoint>>
async function laravel_view_component_attribute_bag_test(): Awaitable<void> {
    await (new ViewComponentAttributeBagTest())->run();
}
