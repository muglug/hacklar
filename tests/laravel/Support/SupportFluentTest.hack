namespace Hacklar\Test\Laravel\Support;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\Fluent;

/**
 * Port of laravel/framework tests/Support/SupportFluentTest.php; the
 * shared assertions, and what they leave out, are in
 * Concerns\TestsInteractsWithDataContract.
 *
 * The constructor tests read getAttributes() rather than the private
 * property through reflection, and FluentArrayIteratorStub is a generator,
 * as the constructor takes any KeyedTraversable. Results are compared with
 * dicts, as Fluent keeps its attributes in a dict.
 * $fluent['key'] is written $fluent->offsetGet('key'), as Hack allows
 * index syntax only on Hack arrays.
 * Left out: testAttributesAreSetByConstructorGivenstdClass — Hack has no
 * stdClass to array conversion.
 * Left out: testMagicMethodsCanBeUsedToSetAttributes, testIssetMagicMethod,
 * testMacroable, the $fluent->name reads and $fluent->attributes() — Hack
 * has no __get, __set, __isset, __unset or __call.
 */
final class SupportFluentTest extends TestCase {
    use Concerns\TestsInteractsWithDataContract;

    public function testAttributesAreSetByConstructor(): void {
        $array = dict['name' => 'Taylor', 'age' => 25];
        $fluent = new Fluent($array);

        self::assertEquals($array, $fluent->getAttributes());
    }

    public function testAttributesAreSetByConstructorGivenArrayIterator(
    ): void {
        $array = dict['name' => 'Taylor', 'age' => 25];
        $items = (): \Generator<string, mixed, void> ==> {
            foreach ($array as $key => $value)
                yield $key => $value;
        };
        $fluent = new Fluent($items());

        self::assertEquals($array, $fluent->getAttributes());
    }

    public function testGetMethodReturnsAttribute(): void {
        $fluent = new Fluent(dict['name' => 'Taylor']);

        self::assertSame('Taylor', $fluent->get('name'));
        self::assertSame('Default', $fluent->get('foo', 'Default'));
    }

    public function testSetMethodSetsAttribute(): void {
        $fluent = new Fluent();

        $fluent->set('name', 'Taylor');
        $fluent->set('developer', true);
        $fluent->set('posts', 25);
        $fluent->set('computer.color', 'silver');

        self::assertSame('Taylor', $fluent->get('name'));
        self::assertTrue($fluent->get('developer'));
        self::assertSame(25, $fluent->get('posts'));
        self::assertSame(dict['color' => 'silver'], $fluent->get('computer'));
    }

    public function testArrayAccessToAttributes(): void {
        $fluent = new Fluent(dict['attributes' => '1']);

        self::assertTrue($fluent->offsetExists('attributes'));
        self::assertEquals(1, $fluent->offsetGet('attributes'));
    }

    public function testToArrayReturnsAttribute(): void {
        $array = dict['name' => 'Taylor', 'age' => 25];
        $fluent = new Fluent($array);

        self::assertEquals($array, $fluent->toArray());
    }

    public function testToJsonEncodesTheToArrayResult(): void {
        $fluent = new Fluent(vec['foo']);
        $results = $fluent->toJson();

        self::assertSame(\json_encode(vec['foo']), $results);
    }

    public function testToPrettyJson(): void {
        $fluent = new Fluent(dict['foo' => 'bar', 'bar' => 'foo']);
        $results = $fluent->toPrettyJson();
        $expected = $fluent->toJson(\JSON_PRETTY_PRINT);

        self::assertEquals(\json_decode($expected), \json_decode($results));
        self::assertSame($expected, $results);
        self::assertTrue(Str\contains($results, "\n"));
        self::assertTrue(Str\contains($results, '    '));
    }

    public function testScope(): void {
        $fluent = new Fluent(dict['user' => dict['name' => 'taylor']]);
        self::assertEquals(
            dict[0 => 'taylor'],
            $fluent->scope('user.name')->toArray(),
        );
        self::assertEquals(
            dict[0 => 'dayle'],
            $fluent->scope('user.age', 'dayle')->toArray(),
        );

        $fluent =
            new Fluent(dict['products' => vec['forge', 'vapour', 'spark']]);
        self::assertEquals(
            dict[0 => 'forge', 1 => 'vapour', 2 => 'spark'],
            $fluent->scope('products')->toArray(),
        );
        self::assertEquals(
            dict[0 => 'foo', 1 => 'bar'],
            $fluent->scope('missing', vec['foo', 'bar'])->toArray(),
        );

        $fluent = new Fluent(dict[
            'authors' => dict[
                'taylor' => dict['products' => vec['forge', 'vapour', 'spark']],
            ],
        ]);
        self::assertEquals(
            dict[0 => 'forge', 1 => 'vapour', 2 => 'spark'],
            $fluent->scope('authors.taylor.products')->toArray(),
        );
    }

    public function testToCollection(): void {
        $fluent = new Fluent(vec['forge', 'vapour', 'spark']);
        self::assertEquals(
            dict[0 => 'forge', 1 => 'vapour', 2 => 'spark'],
            $fluent->collect()->all(),
        );

        $fluent = new Fluent(dict[
            'authors' => dict[
                'taylor' => dict['products' => vec['forge', 'vapour', 'spark']],
            ],
        ]);
        self::assertEquals(
            dict[0 => 'forge', 1 => 'vapour', 2 => 'spark'],
            $fluent->collect('authors.taylor.products')->all(),
        );
    }

    public function testStringMethod(): void {
        $this->assertDataStringContract();
        $this->assertDataStringStrictContract();
    }

    public function testBooleanMethod(): void {
        $this->assertDataBooleanContract();
        $this->assertDataBooleanStrictContract();
        $this->assertDataBooleanStrictNativeValuesContract();
    }

    public function testIntegerMethod(): void {
        $this->assertDataIntegerContract();
        $this->assertDataIntegerStrictContract();
    }

    public function testFloatMethod(): void {
        $this->assertDataFloatContract();
        $this->assertDataFloatStrictContract();
    }

    public function testArrayMethod(): void {
        $this->assertDataArrayContract();
        $this->assertDataArrayArrayableContract();
    }

    public function testCollectMethod(): void {
        $this->assertDataCollectContract();
        $this->assertDataCollectNestedContract();
    }

    public function testDateMethod(): void {
        $this->assertDataDateContract();
    }

    public function testEnumMethod(): void {
        $this->assertDataEnumContract();
        $this->assertDataEnumNestedContract();
    }

    public function testEnumsMethod(): void {
        $this->assertDataEnumsContract();
    }

    public function testFill(): void {
        $fluent = new Fluent(dict['name' => 'John Doe']);

        $fluent->fill(dict[
            'email' => 'john.doe@example.com',
            'age' => 30,
        ]);

        self::assertEquals(
            dict[
                'name' => 'John Doe',
                'email' => 'john.doe@example.com',
                'age' => 30,
            ],
            $fluent->getAttributes(),
        );
    }

    public function testFluentIsIterable(): void {
        $fluent = new Fluent(dict[
            'name' => 'Taylor',
            'role' => 'admin',
        ]);

        $result = dict[];

        foreach ($fluent->getIterator() as $key => $value) {
            $result[$key] = $value;
        }

        self::assertSame(
            dict[
                'name' => 'Taylor',
                'role' => 'admin',
            ],
            $result,
        );
    }

    public function testFluentIsEmpty(): void {
        $fluent = new Fluent();

        self::assertTrue($fluent->isEmpty());
        self::assertFalse($fluent->isNotEmpty());
    }

    public function testFluentIsNotEmpty(): void {
        $fluent = new Fluent(dict[
            'name' => 'Taylor',
            'role' => 'admin',
        ]);

        self::assertTrue($fluent->isNotEmpty());
        self::assertFalse($fluent->isEmpty());
    }

    public function testExistsMethod(): void {
        $this->assertDataExistsContract();
        $this->assertDataExistsNestedContract();
    }

    public function testHasMethod(): void {
        $this->assertDataHasContract();
        $this->assertDataHasNestedContract();
    }

    public function testHasAnyMethod(): void {
        $this->assertDataHasAnyContract();
        $this->assertDataHasAnyNestedContract();
    }

    public function testWhenHasMethod(): void {
        $this->assertDataWhenHasContract();
        $this->assertDataWhenHasNestedContract();
    }

    public function testFilledMethod(): void {
        $this->assertDataFilledContract();
        $this->assertDataFilledNestedContract();
    }

    public function testIsNotFilledMethod(): void {
        $this->assertDataIsNotFilledContract();
        $this->assertDataIsNotFilledNestedContract();
    }

    public function testAnyFilledMethod(): void {
        $this->assertDataAnyFilledContract();
        $this->assertDataAnyFilledNestedContract();
    }

    public function testWhenFilledMethod(): void {
        $this->assertDataWhenFilledContract();
        $this->assertDataWhenFilledNestedContract();
    }

    public function testWhenEnumMethod(): void {
        $this->assertDataWhenEnumContract();
    }

    public function testMissingMethod(): void {
        $this->assertDataMissingContract();
        $this->assertDataMissingNestedContract();
    }

    public function testWhenMissingMethod(): void {
        $this->assertDataWhenMissingContract();
        $this->assertDataWhenMissingNestedContract();
    }

    public function testStrMethod(): void {
        $this->assertDataStrContract();
    }

    public function testClampMethod(): void {
        $this->assertDataClampContract();
    }

    public function testIntervalMethod(): void {
        $this->assertDataIntervalContract();
    }

    public function testUuidMethod(): void {
        $this->assertDataUuidContract();
    }

    public function testUlidMethod(): void {
        $this->assertDataUlidContract();
    }

    public function testOnlyMethod(): void {
        $this->assertDataOnlyContract();
        $this->assertDataOnlyNestedContract();
    }

    public function testExceptMethod(): void {
        $this->assertDataExceptContract();
        $this->assertDataExceptNestedContract();
    }

    public function testNullValues(): void {
        $this->assertDataNullValuesContract();
        $this->assertDataNullValuesIgnoreDefaultsContract();
        $this->assertDataNestedNullValuesContract();
    }

    <<__Override>>
    protected static function arrayToDataFactory(
        dict<arraykey, mixed> $data,
    ): Fluent {
        return new Fluent($data);
    }
}

<<__EntryPoint>>
async function laravel_support_fluent_test(): Awaitable<void> {
    await (new SupportFluentTest())->run();
}
