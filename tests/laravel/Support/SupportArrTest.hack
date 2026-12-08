namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\{
    Arr,
    Collection,
    ItemNotFoundException,
    LazyCollection,
    MultipleItemsFoundException,
};
use type HH\Lib\Ref;
use namespace HH\Lib\{C, Str, Vec};

/**
 * Port of laravel/framework tests/Support/SupportArrTest.php.
 *
 * PHP arrays are written as vecs where the test passes a list, and the
 * expected results are what the port returns: dicts where Laravel keeps
 * keys (numeric string keys as integers), vecs for lists. set, forget,
 * pull and push take the array inout, as Hack containers are values.
 *
 * Left out:
 * - testPushWorksWithArrayObject, testFirstWorksWithArrayObject:
 *   ArrayAccess objects are not read through.
 * - testPluckWithCarbonKeys: Carbon is not ported.
 * - testArrayPluckWithArrayAndObjectValues: object properties are not
 *   read (Hack has no (object) casts).
 *
 * Within ported tests: the ArrayObject cases of testGet and testHas, the (object) casts in
 * testAccessible, testArrayable and testFrom, the enum and WeakMap cases
 * of testFrom, the dynamic property and serialize round trip of testWrap,
 * the string $number cases of testRandom, and the [null] key lists of
 * testHas are dropped. Closure defaults (Laravel's value()) are dropped
 * from testFirst, testLast and testGet. Float keys are their strings (1.1
 * as '1.1'), and PHP's null array keys are ''. hasAny's extra arguments,
 * which PHP ignores, are dropped. Callbacks take the arguments Laravel
 * passes, as Hack checks closure arity, and 'strrev' is a closure.
 * expectException becomes assertThrows, testFirstIsLazy counts
 * enumerations with a generator rather than CountsEnumerations, and the
 * ArrayIterators of the *AcceptsIterables tests are generators, as HHVM's
 * ArrayIterator is not a KeyedTraversable at runtime. testSet also checks
 * the array after its last set().
 */
final class SupportArrTest extends TestCase {
    public function testAccessible(): void {
        self::assertTrue(Arr::accessible(vec[]));
        self::assertTrue(Arr::accessible(vec[1, 2]));
        self::assertTrue(Arr::accessible(dict['a' => 1, 'b' => 2]));
        self::assertTrue(Arr::accessible(new Collection()));

        self::assertFalse(Arr::accessible(null));
        self::assertFalse(Arr::accessible('abc'));
        self::assertFalse(Arr::accessible(new \stdClass()));
        self::assertFalse(Arr::accessible(123));
        self::assertFalse(Arr::accessible(12.34));
        self::assertFalse(Arr::accessible(true));
        self::assertFalse(Arr::accessible(new \DateTime()));
        self::assertFalse(Arr::accessible(() ==> null));
    }

    public function testArrayable(): void {
        self::assertTrue(Arr::arrayable(vec[]));
        self::assertTrue(Arr::arrayable(new ArrTestArrayableObject()));
        self::assertTrue(Arr::arrayable(new ArrTestJsonableObject()));
        self::assertTrue(Arr::arrayable(new ArrTestJsonSerializeObject()));
        self::assertTrue(
            Arr::arrayable(new ArrTestTraversableAndJsonSerializableObject()),
        );

        self::assertFalse(Arr::arrayable(null));
        self::assertFalse(Arr::arrayable('abc'));
        self::assertFalse(Arr::arrayable(new \stdClass()));
        self::assertFalse(Arr::arrayable(123));
        self::assertFalse(Arr::arrayable(12.34));
        self::assertFalse(Arr::arrayable(true));
        self::assertFalse(Arr::arrayable(new \DateTime()));
        self::assertFalse(Arr::arrayable(() ==> null));
    }

    public function testAdd(): void {
        $array = Arr::add(dict['name' => 'Desk'], 'price', 100);
        self::assertEquals(dict['name' => 'Desk', 'price' => 100], $array);

        self::assertEquals(
            dict['surname' => 'Mövsümov'],
            Arr::add(dict[], 'surname', 'Mövsümov'),
        );
        self::assertEquals(
            dict['developer' => dict['name' => 'Ferid']],
            Arr::add(dict[], 'developer.name', 'Ferid'),
        );
        self::assertEquals(dict[1 => 'hAz'], Arr::add(dict[], 1, 'hAz'));
        self::assertEquals(
            dict[1 => dict[1 => 'hAz']],
            Arr::add(dict[], '1.1', 'hAz'),
        );

        // Case where the key already exists
        self::assertEquals(
            dict['type' => 'Table'],
            Arr::add(dict['type' => 'Table'], 'type', 'Chair'),
        );
        self::assertEquals(
            dict['category' => dict['type' => 'Table']],
            Arr::add(
                dict['category' => dict['type' => 'Table']],
                'category.type',
                'Chair',
            ),
        );
    }

    public function testPush(): void {
        $array = dict[];

        Arr::push(inout $array, 'office.furniture', 'Desk');
        self::assertEquals(vec['Desk'], Arr::get($array, 'office.furniture'));

        Arr::push(inout $array, 'office.furniture', 'Chair', 'Lamp');
        self::assertEquals(
            vec['Desk', 'Chair', 'Lamp'],
            Arr::get($array, 'office.furniture'),
        );

        $array = dict[];

        Arr::push(inout $array, null, 'Chris', 'Nuno');
        self::assertEquals(dict[0 => 'Chris', 1 => 'Nuno'], $array);

        Arr::push(inout $array, null, 'Taylor');
        self::assertEquals(
            dict[0 => 'Chris', 1 => 'Nuno', 2 => 'Taylor'],
            $array,
        );

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> {
                $array = dict['foo' => dict['bar' => false]];
                Arr::push(inout $array, 'foo.bar', 'baz');
                return $array;
            },
            'Array value for key [foo.bar] must be an array, boolean found.',
        );
    }

    public function testCollapse(): void {
        // Normal case: a two-dimensional array with different elements
        $data = vec[vec['foo', 'bar'], vec['baz']];
        self::assertEquals(
            dict[0 => 'foo', 1 => 'bar', 2 => 'baz'],
            Arr::collapse($data),
        );

        // Case including numeric and string elements
        $array = vec[vec[1], vec[2], vec[3], vec['foo', 'bar']];
        self::assertEquals(
            dict[0 => 1, 1 => 2, 2 => 3, 3 => 'foo', 4 => 'bar'],
            Arr::collapse($array),
        );

        // Case with empty two-dimensional arrays
        $emptyArray = vec[vec[], vec[], vec[]];
        self::assertSame(dict[], Arr::collapse($emptyArray));

        // Case with both empty arrays and arrays with elements
        $mixedArray = vec[vec[], vec[1, 2], vec[], vec['foo', 'bar']];
        self::assertEquals(
            dict[0 => 1, 1 => 2, 2 => 'foo', 3 => 'bar'],
            Arr::collapse($mixedArray),
        );

        // Case including collections and arrays
        $collection = new Collection(vec['baz', 'boom']);
        $mixedArray =
            vec[vec[1], vec[2], vec[3], vec['foo', 'bar'], $collection];
        self::assertEquals(
            dict[
                0 => 1,
                1 => 2,
                2 => 3,
                3 => 'foo',
                4 => 'bar',
                5 => 'baz',
                6 => 'boom',
            ],
            Arr::collapse($mixedArray),
        );

        // Case including lazy collections
        $mixedArray = vec[
            vec[1],
            LazyCollection::make(vec[2, 3]),
            new Collection(vec[4]),
        ];
        self::assertEquals(
            dict[0 => 1, 1 => 2, 2 => 3, 3 => 4],
            Arr::collapse($mixedArray),
        );
    }

    public function testCrossJoin(): void {
        // Single dimension
        self::assertSame(
            vec[vec[1, 'a'], vec[1, 'b'], vec[1, 'c']],
            Arr::crossJoin(vec[1], vec['a', 'b', 'c']),
        );

        // Square matrix
        self::assertSame(
            vec[vec[1, 'a'], vec[1, 'b'], vec[2, 'a'], vec[2, 'b']],
            Arr::crossJoin(vec[1, 2], vec['a', 'b']),
        );

        // Rectangular matrix
        self::assertSame(
            vec[
                vec[1, 'a'],
                vec[1, 'b'],
                vec[1, 'c'],
                vec[2, 'a'],
                vec[2, 'b'],
                vec[2, 'c'],
            ],
            Arr::crossJoin(vec[1, 2], vec['a', 'b', 'c']),
        );

        // 3D matrix
        self::assertSame(
            vec[
                vec[1, 'a', 'I'],
                vec[1, 'a', 'II'],
                vec[1, 'a', 'III'],
                vec[1, 'b', 'I'],
                vec[1, 'b', 'II'],
                vec[1, 'b', 'III'],
                vec[2, 'a', 'I'],
                vec[2, 'a', 'II'],
                vec[2, 'a', 'III'],
                vec[2, 'b', 'I'],
                vec[2, 'b', 'II'],
                vec[2, 'b', 'III'],
            ],
            Arr::crossJoin(vec[1, 2], vec['a', 'b'], vec['I', 'II', 'III']),
        );

        // With 1 empty dimension
        self::assertEmpty(
            Arr::crossJoin(vec[], vec['a', 'b'], vec['I', 'II', 'III']),
        );
        self::assertEmpty(
            Arr::crossJoin(vec[1, 2], vec[], vec['I', 'II', 'III']),
        );
        self::assertEmpty(Arr::crossJoin(vec[1, 2], vec['a', 'b'], vec[]));

        // With empty arrays
        self::assertEmpty(Arr::crossJoin(vec[], vec[], vec[]));
        self::assertEmpty(Arr::crossJoin(vec[], vec[]));
        self::assertEmpty(Arr::crossJoin(vec[]));

        // Not really a proper usage, still, test for preserving BC
        self::assertSame(vec[vec[]], Arr::crossJoin());
    }

    public function testDivide(): void {
        // Test dividing an empty array
        list($keys, $values) = Arr::divide(dict[]);
        self::assertSame(vec[], $keys);
        self::assertSame(vec[], $values);

        // Test dividing an array with a single key-value pair
        list($keys, $values) = Arr::divide(dict['name' => 'Desk']);
        self::assertEquals(vec['name'], $keys);
        self::assertEquals(vec['Desk'], $values);

        // Test dividing an array with multiple key-value pairs
        list($keys, $values) = Arr::divide(
            dict['name' => 'Desk', 'price' => 100, 'available' => true],
        );
        self::assertEquals(vec['name', 'price', 'available'], $keys);
        self::assertEquals(vec['Desk', 100, true], $values);

        // Test dividing an array with numeric keys
        list($keys, $values) = Arr::divide(dict[0 => 'first', 1 => 'second']);
        self::assertEquals(vec[0, 1], $keys);
        self::assertEquals(vec['first', 'second'], $values);

        // Test dividing an array with null key
        list($keys, $values) = Arr::divide(dict['' => 'Null', 1 => 'one']);
        self::assertEquals(vec['', 1], $keys);
        self::assertEquals(vec['Null', 'one'], $values);

        // Test dividing an array where the keys are arrays
        list($keys, $values) =
            Arr::divide(dict[0 => dict['one' => 1, 2 => 'second'], 1 => 'one']);
        self::assertEquals(vec[0, 1], $keys);
        self::assertEquals(
            vec[dict['one' => 1, 2 => 'second'], 'one'],
            $values,
        );

        // Test dividing an array where the values are arrays
        list($keys, $values) = Arr::divide(
            dict['' => dict['one' => 1, 2 => 'second'], 1 => 'one'],
        );
        self::assertEquals(vec['', 1], $keys);
        self::assertEquals(
            vec[dict['one' => 1, 2 => 'second'], 'one'],
            $values,
        );
    }

    public function testDot(): void {
        $array = Arr::dot(dict['foo' => dict['bar' => 'baz']]);
        self::assertSame(dict['foo.bar' => 'baz'], $array);

        $array = Arr::dot(dict[10 => 100]);
        self::assertSame(dict[10 => 100], $array);

        $array = Arr::dot(dict['foo' => dict[10 => 100]]);
        self::assertSame(dict['foo.10' => 100], $array);

        $array = Arr::dot(dict[]);
        self::assertSame(dict[], $array);

        $array = Arr::dot(dict['foo' => vec[]]);
        self::assertSame(dict['foo' => vec[]], $array);

        $array = Arr::dot(dict['foo' => dict['bar' => vec[]]]);
        self::assertSame(dict['foo.bar' => vec[]], $array);

        $array = Arr::dot(
            dict['name' => 'taylor', 'languages' => dict['php' => true]],
        );
        self::assertSame(
            dict['name' => 'taylor', 'languages.php' => true],
            $array,
        );

        $array = Arr::dot(dict[
            'user' => dict[
                'name' => 'Taylor',
                'age' => 25,
                'languages' => vec['PHP', 'C#'],
            ],
        ]);
        self::assertSame(
            dict[
                'user.name' => 'Taylor',
                'user.age' => 25,
                'user.languages.0' => 'PHP',
                'user.languages.1' => 'C#',
            ],
            $array,
        );

        $array = Arr::dot(dict[
            0 => 'foo',
            'foo' => dict['bar' => 'baz', 'baz' => dict['a' => 'b']],
        ]);
        self::assertSame(
            dict[
                0 => 'foo',
                'foo.bar' => 'baz',
                'foo.baz.a' => 'b',
            ],
            $array,
        );

        $array = Arr::dot(dict[
            'foo' => 'bar',
            'empty_array' => vec[],
            'user' => dict['name' => 'Taylor'],
            'key' => 'value',
        ]);
        self::assertSame(
            dict[
                'foo' => 'bar',
                'empty_array' => vec[],
                'user.name' => 'Taylor',
                'key' => 'value',
            ],
            $array,
        );
    }

    public function testDotWithDepth(): void {
        $array = Arr::dot(
            dict[
                'user' => dict[
                    'name' => 'Taylor',
                    'address' => dict['city' => 'Dallas'],
                ],
            ],
            '',
            1,
        );
        self::assertSame(
            dict[
                'user.name' => 'Taylor',
                'user.address' => dict['city' => 'Dallas'],
            ],
            $array,
        );

        $array = Arr::dot(
            dict[
                'user' =>
                    dict['address' => dict['city' => dict['name' => 'Dallas']]],
            ],
            '',
            2,
        );
        self::assertSame(
            dict[
                'user.address.city' => dict['name' => 'Dallas'],
            ],
            $array,
        );

        $array = Arr::dot(
            dict[
                'user' =>
                    dict['address' => dict['city' => dict['name' => 'Dallas']]],
            ],
            '',
            \INF,
        );
        self::assertSame(
            dict[
                'user.address.city.name' => 'Dallas',
            ],
            $array,
        );

        $array = Arr::dot(
            dict[
                'name' => 'taylor',
                'languages' =>
                    dict['php' => true, 'js' => dict['react' => true]],
            ],
            '',
            1,
        );
        self::assertSame(
            dict[
                'name' => 'taylor',
                'languages.php' => true,
                'languages.js' => dict['react' => true],
            ],
            $array,
        );

        $array = Arr::dot(dict['foo' => dict['bar' => vec[]]], '', 1);
        self::assertSame(dict['foo.bar' => vec[]], $array);

        $array = Arr::dot(
            dict[
                'user' => dict[
                    'name' => 'Taylor',
                    'address' => dict['city' => 'Dallas'],
                ],
            ],
            '',
            0,
        );
        self::assertSame(
            dict[
                'user' => dict[
                    'name' => 'Taylor',
                    'address' => dict['city' => 'Dallas'],
                ],
            ],
            $array,
        );

        $array =
            Arr::dot(dict['user' => dict['name' => 'Taylor']], 'prefix.', 1);
        self::assertSame(dict['prefix.user.name' => 'Taylor'], $array);
    }

    public function testUndot(): void {
        $array = Arr::undot(dict[
            'user.name' => 'Taylor',
            'user.age' => 25,
            'user.languages.0' => 'PHP',
            'user.languages.1' => 'C#',
        ]);
        self::assertEquals(
            dict[
                'user' => dict[
                    'name' => 'Taylor',
                    'age' => 25,
                    'languages' => dict[0 => 'PHP', 1 => 'C#'],
                ],
            ],
            $array,
        );

        $array = Arr::undot(dict[
            'pagination.previous' => '<<',
            'pagination.next' => '>>',
        ]);
        self::assertEquals(
            dict['pagination' => dict['previous' => '<<', 'next' => '>>']],
            $array,
        );

        $array = Arr::undot(dict[
            0 => 'foo',
            'foo.bar' => 'baz',
            'foo.baz' => dict['a' => 'b'],
        ]);
        self::assertEquals(
            dict[
                0 => 'foo',
                'foo' => dict['bar' => 'baz', 'baz' => dict['a' => 'b']],
            ],
            $array,
        );
    }

    public function testExcept(): void {
        $array = dict['name' => 'taylor', 'age' => 26];
        self::assertEquals(dict['age' => 26], Arr::except($array, vec['name']));
        self::assertEquals(dict['age' => 26], Arr::except($array, 'name'));

        $array = dict[
            'name' => 'taylor',
            'framework' => dict['language' => 'PHP', 'name' => 'Laravel'],
        ];
        self::assertEquals(
            dict['name' => 'taylor'],
            Arr::except($array, 'framework'),
        );
        self::assertEquals(
            dict['name' => 'taylor', 'framework' => dict['name' => 'Laravel']],
            Arr::except($array, 'framework.language'),
        );
        self::assertEquals(
            dict['framework' => dict['language' => 'PHP']],
            Arr::except($array, vec['name', 'framework.name']),
        );

        $array = dict[1 => 'hAz', 2 => dict[5 => 'foo', 12 => 'baz']];
        self::assertEquals(dict[1 => 'hAz'], Arr::except($array, 2));
        self::assertEquals(
            dict[1 => 'hAz', 2 => dict[12 => 'baz']],
            Arr::except($array, '2.5'),
        );
    }

    public function testExceptValues(): void {
        $array = dict['name' => 'taylor', 'age' => 26, 'city' => 'austin'];
        self::assertEquals(
            dict['name' => 'taylor', 'city' => 'austin'],
            Arr::exceptValues($array, vec[26]),
        );
        self::assertEquals(
            dict['name' => 'taylor', 'city' => 'austin'],
            Arr::exceptValues($array, 26),
        );

        $array = vec['foo', 'bar', 'baz', 'qux'];
        self::assertEquals(
            dict[1 => 'bar', 3 => 'qux'],
            Arr::exceptValues($array, vec['foo', 'baz']),
        );
        self::assertEquals(
            dict[0 => 'foo', 1 => 'bar', 3 => 'qux'],
            Arr::exceptValues($array, 'baz'),
        );

        $array = vec[1, 2, 3, 4, 5];
        self::assertEquals(
            dict[0 => 1, 1 => 2, 4 => 5],
            Arr::exceptValues($array, vec[3, 4]),
        );

        $array = dict['a' => 1, 'b' => 2, 'c' => 1, 'd' => 3];
        self::assertEquals(
            dict['b' => 2, 'd' => 3],
            Arr::exceptValues($array, 1),
        );

        self::assertSame(dict[], Arr::exceptValues(vec[], 'foo'));
        self::assertEquals(
            dict[0 => 'foo', 1 => 'bar'],
            Arr::exceptValues(vec['foo', 'bar'], vec[]),
        );

        $array = vec[1, '1', 2, '2', 3];
        self::assertEquals(
            dict[1 => '1', 3 => '2'],
            Arr::exceptValues($array, vec[1, 2, 3], true),
        );
        self::assertSame(dict[], Arr::exceptValues($array, vec[1, 2, 3]));

        $array = dict['a' => true, 'b' => false, 'c' => 1, 'd' => 0];
        self::assertEquals(
            dict['a' => true, 'b' => false],
            Arr::exceptValues($array, vec[1, 0], true),
        );
        self::assertSame(dict[], Arr::exceptValues($array, vec[1, 0]));
    }

    public function testExists(): void {
        self::assertTrue(Arr::exists(vec[1], 0));
        self::assertTrue(Arr::exists(vec[null], 0));
        self::assertTrue(Arr::exists(dict['a' => 1], 'a'));
        self::assertTrue(Arr::exists(dict['a' => null], 'a'));
        self::assertTrue(Arr::exists(new Collection(dict['a' => null]), 'a'));

        self::assertFalse(Arr::exists(vec[1], 1));
        self::assertFalse(Arr::exists(vec[null], 1));
        self::assertFalse(Arr::exists(dict['a' => 1], 0));
        self::assertFalse(Arr::exists(new Collection(dict['a' => null]), 'b'));
    }

    public function testWhereNotNull(): void {
        $array = vec(Arr::whereNotNull(vec[null, 0, false, '', null, vec[]]));
        self::assertEquals(vec[0, false, '', vec[]], $array);

        $array = vec(Arr::whereNotNull(vec[1, 2, 3]));
        self::assertEquals(vec[1, 2, 3], $array);

        $array = vec(Arr::whereNotNull(vec[null, null, null]));
        self::assertSame(vec[], $array);

        $array = vec(Arr::whereNotNull(vec['a', null, 'b', null, 'c']));
        self::assertEquals(vec['a', 'b', 'c'], $array);

        $class = new \stdClass();
        $function = () ==> null;
        $array = vec(Arr::whereNotNull(
            vec[null, 1, 'string', 0.0, false, vec[], $class, $function],
        ));
        self::assertEquals(
            vec[1, 'string', 0.0, false, vec[], $class, $function],
            $array,
        );
    }

    public function testFirst(): void {
        $array = vec[100, 200, 300];

        // Callback is null and array is empty
        self::assertNull(Arr::first(vec[], null));
        self::assertSame('foo', Arr::first(vec[], null, 'foo'));

        // Callback is null and array is not empty
        self::assertEquals(100, Arr::first($array));

        // Callback is not null and array is not empty
        $value = Arr::first($array, ($value, $_) ==> $value >= 150);
        self::assertEquals(200, $value);

        // Callback is not null, array is not empty but no satisfied item
        $value2 = Arr::first($array, ($value, $_) ==> $value > 300);
        $value3 = Arr::first($array, ($value, $_) ==> $value > 300, 'bar');
        $value5 = Arr::first($array, ($_, $key) ==> $key < 2);
        self::assertNull($value2);
        self::assertSame('bar', $value3);
        self::assertEquals(100, $value5);

        self::assertNull(Arr::first(self::emptyCursor()));
    }

    public function testFirstIsLazy(): void {
        $count = new Ref(0);
        Arr::first(self::countingCursor($count), ($value, $_) ==> $value === 2);
        self::assertSame(2, $count->value);
    }

    public function testFirstWorksWithYieldFrom(): void {
        self::assertSame(
            'Laptop',
            Arr::first(
                self::products(),
                ($product, $_) ==> $product === 'Laptop',
            ),
        );
    }

    public function testJoin(): void {
        self::assertSame('a, b, c', Arr::join(vec['a', 'b', 'c'], ', '));

        self::assertSame(
            'a, b and c',
            Arr::join(vec['a', 'b', 'c'], ', ', ' and '),
        );

        self::assertSame('a and b', Arr::join(vec['a', 'b'], ', ', ' and '));

        self::assertSame('a', Arr::join(vec['a'], ', ', ' and '));

        self::assertSame('', Arr::join(vec[], ', ', ' and '));
    }

    public function testLast(): void {
        $array = vec[100, 200, 300];

        // Callback is null and array is empty
        self::assertNull(Arr::last(vec[], null));
        self::assertSame('foo', Arr::last(vec[], null, 'foo'));

        // Callback is null and array is not empty
        self::assertEquals(300, Arr::last($array));

        // Callback is not null and array is not empty
        $value = Arr::last($array, ($value, $_) ==> $value < 250);
        self::assertEquals(200, $value);

        // Callback is not null, array is not empty but no satisfied item
        $value2 = Arr::last($array, ($value, $_) ==> $value > 300);
        $value3 = Arr::last($array, ($value, $_) ==> $value > 300, 'bar');
        $value5 = Arr::last($array, ($_, $key) ==> $key < 2);
        self::assertNull($value2);
        self::assertSame('bar', $value3);
        self::assertEquals(200, $value5);
    }

    public function testLastAcceptsIterables(): void {
        $items = dict['first' => 100, 'second' => 200, 'third' => 300];

        self::assertSame(300, Arr::last(self::iterate($items)));
        self::assertSame(
            200,
            Arr::last(self::iterate($items), ($_, $key) ==> $key !== 'third'),
        );
        self::assertSame(
            'default',
            Arr::last(self::iterate(dict[]), null, 'default'),
        );
    }

    public function testFlatten(): void {
        // Flat arrays are unaffected
        $array = vec['#foo', '#bar', '#baz'];
        self::assertEquals(vec['#foo', '#bar', '#baz'], Arr::flatten($array));

        // Nested arrays are flattened with existing flat items
        $array = vec[vec['#foo', '#bar'], '#baz'];
        self::assertEquals(vec['#foo', '#bar', '#baz'], Arr::flatten($array));

        // Flattened array includes "null" items
        $array = vec[vec['#foo', null], '#baz', null];
        self::assertEquals(
            vec['#foo', null, '#baz', null],
            Arr::flatten($array),
        );

        // Sets of nested arrays are flattened
        $array = vec[vec['#foo', '#bar'], vec['#baz']];
        self::assertEquals(vec['#foo', '#bar', '#baz'], Arr::flatten($array));

        // Deeply nested arrays are flattened
        $array = vec[vec['#foo', vec['#bar']], vec['#baz']];
        self::assertEquals(vec['#foo', '#bar', '#baz'], Arr::flatten($array));

        // Nested arrays are flattened alongside arrays
        $array = vec[new Collection(vec['#foo', '#bar']), vec['#baz']];
        self::assertEquals(vec['#foo', '#bar', '#baz'], Arr::flatten($array));

        // Nested arrays containing plain arrays are flattened
        $array = vec[new Collection(vec['#foo', vec['#bar']]), vec['#baz']];
        self::assertEquals(vec['#foo', '#bar', '#baz'], Arr::flatten($array));

        // Nested arrays containing arrays are flattened
        $array = vec[vec['#foo', new Collection(vec['#bar'])], vec['#baz']];
        self::assertEquals(vec['#foo', '#bar', '#baz'], Arr::flatten($array));

        // Nested arrays containing arrays containing arrays are flattened
        $array = vec[
            vec['#foo', new Collection(vec['#bar', vec['#zap']])],
            vec['#baz'],
        ];
        self::assertEquals(
            vec['#foo', '#bar', '#zap', '#baz'],
            Arr::flatten($array),
        );
    }

    public function testFlattenWithLazyCollections(): void {
        $array = vec[
            LazyCollection::make(vec['#foo', vec['#bar']]),
            vec['#baz', LazyCollection::make(vec['#zap'])],
        ];
        self::assertEquals(
            vec['#foo', '#bar', '#baz', '#zap'],
            Arr::flatten($array),
        );
    }

    public function testFlattenWithDepth(): void {
        // No depth flattens recursively
        $array = vec[vec['#foo', vec['#bar', vec['#baz']]], '#zap'];
        self::assertEquals(
            vec['#foo', '#bar', '#baz', '#zap'],
            Arr::flatten($array),
        );

        // Specifying a depth only flattens to that depth
        $array = vec[vec['#foo', vec['#bar', vec['#baz']]], '#zap'];
        self::assertEquals(
            vec['#foo', vec['#bar', vec['#baz']], '#zap'],
            Arr::flatten($array, 1),
        );

        $array = vec[vec['#foo', vec['#bar', vec['#baz']]], '#zap'];
        self::assertEquals(
            vec['#foo', '#bar', vec['#baz'], '#zap'],
            Arr::flatten($array, 2),
        );
    }

    public function testGet(): void {
        $array = dict['products.desk' => dict['price' => 100]];
        self::assertEquals(
            dict['price' => 100],
            Arr::get($array, 'products.desk'),
        );

        $array = dict['products' => dict['desk' => dict['price' => 100]]];
        $value = Arr::get($array, 'products.desk');
        self::assertEquals(dict['price' => 100], $value);

        // Test null array values
        $array = dict['foo' => null, 'bar' => dict['baz' => null]];
        self::assertNull(Arr::get($array, 'foo', 'default'));
        self::assertNull(Arr::get($array, 'bar.baz', 'default'));

        // Test null key returns the whole array
        $array = vec['foo', 'bar'];
        self::assertEquals($array, Arr::get($array, null));

        // Test $array not an array
        self::assertSame('default', Arr::get(null, 'foo', 'default'));
        self::assertSame('default', Arr::get(false, 'foo', 'default'));

        // Test $array not an array and key is null
        self::assertSame('default', Arr::get(null, null, 'default'));

        // Test $array is empty and key is null
        self::assertEmpty(Arr::get(vec[], null));
        self::assertEmpty(Arr::get(vec[], null, 'default'));

        // Test numeric keys
        $array = dict[
            'products' => vec[
                dict['name' => 'desk'],
                dict['name' => 'chair'],
            ],
        ];
        self::assertSame('desk', Arr::get($array, 'products.0.name'));
        self::assertSame('chair', Arr::get($array, 'products.1.name'));

        // Test return default value for non-existing key.
        $array = dict['names' => dict['developer' => 'taylor']];
        self::assertSame(
            'dayle',
            Arr::get($array, 'names.otherDeveloper', 'dayle'),
        );

        // Test array has a null key
        self::assertSame('bar', Arr::get(dict['' => 'bar'], ''));
        self::assertSame('bar', Arr::get(dict['' => dict['' => 'bar']], '.'));
    }

    public function testItGetsAString(): void {
        $test_array = dict['string' => 'foo bar', 'integer' => 1234];

        // Test string values are returned as strings
        self::assertSame('foo bar', Arr::string($test_array, 'string'));

        // Test that default string values are returned for missing keys
        self::assertSame(
            'default',
            Arr::string($test_array, 'missing_key', 'default'),
        );

        // Test that an exception is raised if the value is not a string
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> Arr::string($test_array, 'integer'),
            'Array value for key [integer] must be a string, integer found.',
        );
    }

    public function testItGetsAnInteger(): void {
        $test_array = dict['string' => 'foo bar', 'integer' => 1234];

        // Test integer values are returned as integers
        self::assertSame(1234, Arr::integer($test_array, 'integer'));

        // Test that default integer values are returned for missing keys
        self::assertSame(999, Arr::integer($test_array, 'missing_key', 999));

        // Test that an exception is raised if the value is not an integer
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> Arr::integer($test_array, 'string'),
            'Array value for key [string] must be an integer, string found.',
        );
    }

    public function testItGetsAFloat(): void {
        $test_array = dict['string' => 'foo bar', 'float' => 12.34];

        // Test float values are returned as floats
        self::assertSame(12.34, Arr::float($test_array, 'float'));

        // Test that default float values are returned for missing keys
        self::assertSame(56.78, Arr::float($test_array, 'missing_key', 56.78));

        // Test that an exception is raised if the value is not a float
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> Arr::float($test_array, 'string'),
            'Array value for key [string] must be a float, string found.',
        );
    }

    public function testItGetsABoolean(): void {
        $test_array = dict['string' => 'foo bar', 'boolean' => true];

        // Test boolean values are returned as booleans
        self::assertTrue(Arr::boolean($test_array, 'boolean'));

        // Test that default boolean values are returned for missing keys
        self::assertTrue(Arr::boolean($test_array, 'missing_key', true));

        // Test that an exception is raised if the value is not a boolean
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> Arr::boolean($test_array, 'string'),
            'Array value for key [string] must be a boolean, string found.',
        );
    }

    public function testItGetsAnArray(): void {
        $test_array = dict['string' => 'foo bar', 'array' => vec['foo', 'bar']];

        // Test array values are returned as arrays
        self::assertSame(vec['foo', 'bar'], Arr::array($test_array, 'array'));

        // Test that default array values are returned for missing keys
        self::assertSame(
            vec[1, 'two'],
            Arr::array($test_array, 'missing_key', vec[1, 'two']),
        );

        // Test that an exception is raised if the value is not an array
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> Arr::array($test_array, 'string'),
            'Array value for key [string] must be an array, string found.',
        );
    }

    public function testHas(): void {
        $array = dict['products.desk' => dict['price' => 100]];
        self::assertTrue(Arr::has($array, 'products.desk'));

        $array = dict['products' => dict['desk' => dict['price' => 100]]];
        self::assertTrue(Arr::has($array, 'products.desk'));
        self::assertTrue(Arr::has($array, 'products.desk.price'));
        self::assertFalse(Arr::has($array, 'products.foo'));
        self::assertFalse(Arr::has($array, 'products.desk.foo'));

        $array = dict['foo' => null, 'bar' => dict['baz' => null]];
        self::assertTrue(Arr::has($array, 'foo'));
        self::assertTrue(Arr::has($array, 'bar.baz'));

        $array = vec['foo', 'bar'];
        self::assertFalse(Arr::has($array, null));

        self::assertFalse(Arr::has(null, 'foo'));
        self::assertFalse(Arr::has(false, 'foo'));

        self::assertFalse(Arr::has(null, null));
        self::assertFalse(Arr::has(vec[], null));

        $array = dict['products' => dict['desk' => dict['price' => 100]]];
        self::assertTrue(Arr::has($array, vec['products.desk']));
        self::assertTrue(
            Arr::has($array, vec['products.desk', 'products.desk.price']),
        );
        self::assertTrue(Arr::has($array, vec['products', 'products']));
        self::assertFalse(Arr::has($array, vec['foo']));
        self::assertFalse(Arr::has($array, vec[]));
        self::assertFalse(
            Arr::has($array, vec['products.desk', 'products.price']),
        );

        $array = dict[
            'products' => vec[
                dict['name' => 'desk'],
            ],
        ];
        self::assertTrue(Arr::has($array, 'products.0.name'));
        self::assertFalse(Arr::has($array, 'products.0.price'));

        self::assertTrue(Arr::has(dict['' => 'some'], ''));
        self::assertTrue(Arr::has(dict['' => 'some'], vec['']));
        self::assertFalse(Arr::has(vec[''], ''));
        self::assertFalse(Arr::has(vec[], ''));
        self::assertFalse(Arr::has(vec[], vec['']));
    }

    public function testHasAllMethod(): void {
        $array = dict['name' => 'Taylor', 'age' => '', 'city' => null];
        self::assertTrue(Arr::hasAll($array, 'name'));
        self::assertTrue(Arr::hasAll($array, 'age'));
        self::assertFalse(Arr::hasAll($array, vec['age', 'car']));
        self::assertTrue(Arr::hasAll($array, 'city'));
        self::assertFalse(Arr::hasAll($array, vec['city', 'some']));
        self::assertTrue(Arr::hasAll($array, vec['name', 'age', 'city']));
        self::assertFalse(
            Arr::hasAll($array, vec['name', 'age', 'city', 'country']),
        );

        $array = dict['user' => dict['name' => 'Taylor']];
        self::assertTrue(Arr::hasAll($array, 'user.name'));
        self::assertFalse(Arr::hasAll($array, 'user.age'));

        $array = dict['name' => 'Taylor', 'age' => '', 'city' => null];
        self::assertFalse(Arr::hasAll($array, 'foo'));
        self::assertFalse(Arr::hasAll($array, 'bar'));
        self::assertFalse(Arr::hasAll($array, 'baz'));
        self::assertFalse(Arr::hasAll($array, 'bah'));
        self::assertFalse(Arr::hasAll($array, vec['foo', 'bar', 'baz', 'bar']));
    }

    public function testHasAnyMethod(): void {
        $array = dict['name' => 'Taylor', 'age' => '', 'city' => null];
        self::assertTrue(Arr::hasAny($array, 'name'));
        self::assertTrue(Arr::hasAny($array, 'age'));
        self::assertTrue(Arr::hasAny($array, 'city'));
        self::assertFalse(Arr::hasAny($array, 'foo'));
        self::assertTrue(Arr::hasAny($array, 'name'));
        self::assertTrue(Arr::hasAny($array, vec['name', 'email']));

        $array = dict['name' => 'Taylor', 'email' => 'foo'];
        self::assertTrue(Arr::hasAny($array, 'name'));
        self::assertFalse(Arr::hasAny($array, 'surname'));
        self::assertFalse(Arr::hasAny($array, vec['surname', 'password']));

        $array = dict['foo' => dict['bar' => null, 'baz' => '']];
        self::assertTrue(Arr::hasAny($array, 'foo.bar'));
        self::assertTrue(Arr::hasAny($array, 'foo.baz'));
        self::assertFalse(Arr::hasAny($array, 'foo.bax'));
        self::assertTrue(Arr::hasAny($array, vec['foo.bax', 'foo.baz']));
    }

    public function testEvery(): void {
        self::assertFalse(
            Arr::every(vec<mixed>[1, 2], ($value, $_) ==> $value is string),
        );
        self::assertFalse(
            Arr::every(vec<mixed>['foo', 2], ($value, $_) ==> $value is string),
        );
        self::assertTrue(
            Arr::every(
                vec<mixed>['foo', 'bar'],
                ($value, $_) ==> $value is string,
            ),
        );
    }

    public function testEveryAcceptsIterables(): void {
        $items = self::iterate(dict['first' => 1, 'second' => 2]);

        self::assertTrue(
            Arr::every($items, ($value, $key) ==> $key is string && $value > 0),
        );
    }

    public function testSome(): void {
        self::assertFalse(
            Arr::some(vec<mixed>[1, 2], ($value, $_) ==> $value is string),
        );
        self::assertTrue(
            Arr::some(vec<mixed>['foo', 2], ($value, $_) ==> $value is string),
        );
        self::assertTrue(
            Arr::some(
                vec<mixed>['foo', 'bar'],
                ($value, $_) ==> $value is string,
            ),
        );
    }

    public function testSomeAcceptsIterables(): void {
        $items = self::iterate(dict['first' => 1, 'second' => 2]);

        self::assertTrue(
            Arr::some(
                $items,
                ($value, $key) ==> $key === 'second' && $value === 2,
            ),
        );
    }

    public function testIsAssoc(): void {
        self::assertTrue(Arr::isAssoc(dict['a' => 'a', 0 => 'b']));
        self::assertTrue(Arr::isAssoc(dict[1 => 'a', 0 => 'b']));
        self::assertTrue(Arr::isAssoc(dict[1 => 'a', 2 => 'b']));
        self::assertFalse(Arr::isAssoc(dict[0 => 'a', 1 => 'b']));
        self::assertFalse(Arr::isAssoc(vec['a', 'b']));

        self::assertFalse(Arr::isAssoc(vec[]));
        self::assertFalse(Arr::isAssoc(vec[1, 2, 3]));
        self::assertFalse(Arr::isAssoc(vec['foo', 2, 3]));
        self::assertFalse(Arr::isAssoc(dict[0 => 'foo', 1 => 'bar']));

        self::assertTrue(Arr::isAssoc(dict[1 => 'foo', 2 => 'bar']));
        self::assertTrue(Arr::isAssoc(dict[0 => 'foo', 'bar' => 'baz']));
        self::assertTrue(Arr::isAssoc(dict[0 => 'foo', 2 => 'bar']));
        self::assertTrue(Arr::isAssoc(dict['foo' => 'bar', 'baz' => 'qux']));
    }

    public function testIsList(): void {
        self::assertTrue(Arr::isList(vec[]));
        self::assertTrue(Arr::isList(vec[1, 2, 3]));
        self::assertTrue(Arr::isList(vec['foo', 2, 3]));
        self::assertTrue(Arr::isList(vec['foo', 'bar']));
        self::assertTrue(Arr::isList(dict[0 => 'foo', 1 => 'bar']));
        self::assertTrue(Arr::isList(dict[0 => 'foo', 1 => 'bar']));

        self::assertFalse(Arr::isList(dict[-1 => 1]));
        self::assertFalse(Arr::isList(dict[-1 => 1, 0 => 2]));
        self::assertFalse(Arr::isList(dict[1 => 'foo', 2 => 'bar']));
        self::assertFalse(Arr::isList(dict[1 => 'foo', 0 => 'bar']));
        self::assertFalse(Arr::isList(dict[0 => 'foo', 'bar' => 'baz']));
        self::assertFalse(Arr::isList(dict[0 => 'foo', 2 => 'bar']));
        self::assertFalse(Arr::isList(dict['foo' => 'bar', 'baz' => 'qux']));
    }

    public function testOnly(): void {
        $array = dict['name' => 'Desk', 'price' => 100, 'orders' => 10];
        $array = Arr::only($array, vec['name', 'price']);
        self::assertEquals(dict['name' => 'Desk', 'price' => 100], $array);
        self::assertEmpty(Arr::only($array, vec['nonExistingKey']));

        self::assertEmpty(Arr::only($array, null));

        // Test with array having numeric keys
        self::assertEquals(
            dict[0 => 'foo'],
            Arr::only(vec['foo', 'bar', 'baz'], 0),
        );
        self::assertEquals(
            dict[1 => 'bar', 2 => 'baz'],
            Arr::only(vec['foo', 'bar', 'baz'], vec[1, 2]),
        );
        self::assertEmpty(Arr::only(vec['foo', 'bar', 'baz'], vec[3]));

        // Test with array having numeric key and string key
        self::assertEquals(
            dict[0 => 'foo'],
            Arr::only(dict[0 => 'foo', 'bar' => 'baz'], 0),
        );
        self::assertEquals(
            dict['bar' => 'baz'],
            Arr::only(dict[0 => 'foo', 'bar' => 'baz'], 'bar'),
        );
    }

    public function testOnlyValues(): void {
        $array = dict['name' => 'taylor', 'age' => 26, 'city' => 'austin'];
        self::assertEquals(dict['age' => 26], Arr::onlyValues($array, vec[26]));
        self::assertEquals(dict['age' => 26], Arr::onlyValues($array, 26));

        $array = vec['foo', 'bar', 'baz', 'qux'];
        self::assertEquals(
            dict[0 => 'foo', 2 => 'baz'],
            Arr::onlyValues($array, vec['foo', 'baz']),
        );
        self::assertEquals(dict[2 => 'baz'], Arr::onlyValues($array, 'baz'));

        $array = vec[1, 2, 3, 4, 5];
        self::assertEquals(
            dict[2 => 3, 3 => 4],
            Arr::onlyValues($array, vec[3, 4]),
        );

        $array = dict['a' => 1, 'b' => 2, 'c' => 1, 'd' => 3];
        self::assertEquals(
            dict['a' => 1, 'c' => 1],
            Arr::onlyValues($array, 1),
        );

        self::assertSame(dict[], Arr::onlyValues(vec[], 'foo'));
        self::assertSame(dict[], Arr::onlyValues(vec['foo', 'bar'], vec[]));

        $array = vec[1, '1', 2, '2', 3];
        self::assertEquals(
            dict[0 => 1, 2 => 2, 4 => 3],
            Arr::onlyValues($array, vec[1, 2, 3], true),
        );
        self::assertEquals(
            dict[0 => 1, 1 => '1', 2 => 2, 3 => '2', 4 => 3],
            Arr::onlyValues($array, vec[1, 2, 3]),
        );

        $array = dict['a' => true, 'b' => false, 'c' => 1, 'd' => 0];
        self::assertEquals(
            dict['c' => 1, 'd' => 0],
            Arr::onlyValues($array, vec[1, 0], true),
        );
        self::assertEquals(
            dict['a' => true, 'b' => false, 'c' => 1, 'd' => 0],
            Arr::onlyValues($array, vec[1, 0]),
        );
    }

    public function testPluck(): void {
        $data = dict[
            'post-1' => dict[
                'comments' => dict[
                    'tags' => vec[
                        '#foo',
                        '#bar',
                    ],
                ],
            ],
            'post-2' => dict[
                'comments' => dict[
                    'tags' => vec[
                        '#baz',
                    ],
                ],
            ],
        ];

        self::assertEquals(
            dict[
                0 => dict[
                    'tags' => vec[
                        '#foo',
                        '#bar',
                    ],
                ],
                1 => dict[
                    'tags' => vec[
                        '#baz',
                    ],
                ],
            ],
            Arr::pluck($data, 'comments'),
        );

        self::assertEquals(
            dict[0 => vec['#foo', '#bar'], 1 => vec['#baz']],
            Arr::pluck($data, 'comments.tags'),
        );
        self::assertEquals(
            dict[0 => null, 1 => null],
            Arr::pluck($data, 'foo'),
        );
        self::assertEquals(
            dict[0 => null, 1 => null],
            Arr::pluck($data, 'foo.bar'),
        );

        $array = vec[
            dict['developer' => dict['name' => 'Taylor']],
            dict['developer' => dict['name' => 'Abigail']],
        ];

        $array = Arr::pluck($array, 'developer.name');

        self::assertEquals(dict[0 => 'Taylor', 1 => 'Abigail'], $array);
    }

    public function testPluckWithArrayValue(): void {
        $array = vec[
            dict['developer' => dict['name' => 'Taylor']],
            dict['developer' => dict['name' => 'Abigail']],
        ];
        $array = Arr::pluck($array, vec['developer', 'name']);
        self::assertEquals(dict[0 => 'Taylor', 1 => 'Abigail'], $array);
    }

    public function testPluckWithKeys(): void {
        $array = vec[
            dict['name' => 'Taylor', 'role' => 'developer'],
            dict['name' => 'Abigail', 'role' => 'developer'],
        ];

        $test1 = Arr::pluck($array, 'role', 'name');
        $test2 = Arr::pluck($array, null, 'name');

        self::assertEquals(
            dict[
                'Taylor' => 'developer',
                'Abigail' => 'developer',
            ],
            $test1,
        );

        self::assertEquals(
            dict[
                'Taylor' => dict['name' => 'Taylor', 'role' => 'developer'],
                'Abigail' => dict['name' => 'Abigail', 'role' => 'developer'],
            ],
            $test2,
        );
    }

    public function testArrayPluckWithNestedKeys(): void {
        $array = vec[
            dict['user' => vec['taylor', 'otwell']],
            dict['user' => vec['dayle', 'rees']],
        ];
        self::assertEquals(
            dict[0 => 'taylor', 1 => 'dayle'],
            Arr::pluck($array, 'user.0'),
        );
        self::assertEquals(
            dict[0 => 'taylor', 1 => 'dayle'],
            Arr::pluck($array, vec['user', 0]),
        );
        self::assertEquals(
            dict['taylor' => 'otwell', 'dayle' => 'rees'],
            Arr::pluck($array, 'user.1', 'user.0'),
        );
        self::assertEquals(
            dict['taylor' => 'otwell', 'dayle' => 'rees'],
            Arr::pluck($array, vec['user', 1], vec['user', 0]),
        );
    }

    public function testArrayPluckWithNestedArrays(): void {
        $array = vec[
            dict[
                'account' => 'a',
                'users' => vec[
                    dict[
                        'first' => 'taylor',
                        'last' => 'otwell',
                        'email' => 'taylorotwell@gmail.com',
                    ],
                ],
            ],
            dict[
                'account' => 'b',
                'users' => vec[
                    dict['first' => 'abigail', 'last' => 'otwell'],
                    dict['first' => 'dayle', 'last' => 'rees'],
                ],
            ],
        ];

        self::assertEquals(
            dict[0 => vec['taylor'], 1 => vec['abigail', 'dayle']],
            Arr::pluck($array, 'users.*.first'),
        );
        self::assertEquals(
            dict['a' => vec['taylor'], 'b' => vec['abigail', 'dayle']],
            Arr::pluck($array, 'users.*.first', 'account'),
        );
        self::assertEquals(
            dict[0 => vec['taylorotwell@gmail.com'], 1 => vec[null, null]],
            Arr::pluck($array, 'users.*.email'),
        );
    }

    public function testMap(): void {
        $data = dict['first' => 'taylor', 'last' => 'otwell'];
        $mapped =
            Arr::map($data, ($value, $key) ==> $key.'-'.Str\reverse($value));
        self::assertEquals(
            dict['first' => 'first-rolyat', 'last' => 'last-llewto'],
            $mapped,
        );
        self::assertEquals(
            dict['first' => 'taylor', 'last' => 'otwell'],
            $data,
        );
    }

    public function testMapWithEmptyArray(): void {
        $mapped = Arr::map(
            dict[],
            (mixed $value, arraykey $key) ==> (string)$key.'-'.(string)$value,
        );
        self::assertSame(dict[], $mapped);
    }

    public function testMapNullValues(): void {
        $data = dict['first' => 'taylor', 'last' => null];
        $mapped = Arr::map($data, ($value, $key) ==> $key.'-'.($value ?? ''));
        self::assertEquals(
            dict['first' => 'first-taylor', 'last' => 'last-'],
            $mapped,
        );
    }

    public function testMapWithKeys(): void {
        $data = vec[
            dict['name' => 'Blastoise', 'type' => 'Water', 'idx' => 9],
            dict['name' => 'Charmander', 'type' => 'Fire', 'idx' => 4],
            dict['name' => 'Dragonair', 'type' => 'Dragon', 'idx' => 148],
        ];

        $data = Arr::mapWithKeys(
            $data,
            ($pokemon, $_) ==> dict[
                $pokemon['name'] => $pokemon['type'],
            ],
        );

        self::assertEquals(
            dict[
                'Blastoise' => 'Water',
                'Charmander' => 'Fire',
                'Dragonair' => 'Dragon',
            ],
            $data,
        );
    }

    public function testMapByReference(): void {
        $data = dict['first' => 'taylor', 'last' => 'otwell'];
        $mapped = Arr::map($data, ($value, $_) ==> \strrev($value));

        self::assertEquals(
            dict['first' => 'rolyat', 'last' => 'llewto'],
            $mapped,
        );
        self::assertEquals(
            dict['first' => 'taylor', 'last' => 'otwell'],
            $data,
        );
    }

    public function testMapSpread(): void {
        $c = vec[vec[1, 'a'], vec[2, 'b']];

        $result = Arr::mapSpread(
            $c,
            (mixed ...$args) ==> (string)$args[0].'-'.(string)$args[1],
        );
        self::assertEquals(dict[0 => '1-a', 1 => '2-b'], $result);

        $result = Arr::mapSpread(
            $c,
            (mixed ...$args) ==>
                (string)$args[0].'-'.(string)$args[1].'-'.(string)$args[2],
        );
        self::assertEquals(dict[0 => '1-a-0', 1 => '2-b-1'], $result);
    }

    public function testPrepend(): void {
        $array = Arr::prepend(vec['one', 'two', 'three', 'four'], 'zero');
        self::assertEquals(
            dict[
                0 => 'zero',
                1 => 'one',
                2 => 'two',
                3 => 'three',
                4 => 'four',
            ],
            $array,
        );

        $array = Arr::prepend(dict['one' => 1, 'two' => 2], 0, 'zero');
        self::assertEquals(dict['zero' => 0, 'one' => 1, 'two' => 2], $array);

        $array = Arr::prepend(dict['one' => 1, 'two' => 2], 0, '');
        self::assertEquals(dict['' => 0, 'one' => 1, 'two' => 2], $array);

        $array = Arr::prepend(vec['one', 'two'], null, '');
        self::assertEquals(dict['' => null, 0 => 'one', 1 => 'two'], $array);

        $array = Arr::prepend(vec[], 'zero');
        self::assertEquals(dict[0 => 'zero'], $array);

        $array = Arr::prepend(vec[''], 'zero');
        self::assertEquals(dict[0 => 'zero', 1 => ''], $array);

        $array = Arr::prepend(vec['one', 'two'], vec['zero']);
        self::assertEquals(
            dict[0 => vec['zero'], 1 => 'one', 2 => 'two'],
            $array,
        );

        $array = Arr::prepend(vec['one', 'two'], vec['zero'], 'key');
        self::assertEquals(
            dict['key' => vec['zero'], 0 => 'one', 1 => 'two'],
            $array,
        );

        $array = Arr::prepend(vec['one', 'two'], vec['zero'], '');
        self::assertEquals(
            dict[0 => 'one', 1 => 'two', '' => vec['zero']],
            $array,
        );

        $array = Arr::prepend(
            dict[0 => 'one', 1 => 'two', '' => 'three'],
            vec['zero'],
            '',
        );
        self::assertEquals(
            dict[0 => 'one', 1 => 'two', '' => vec['zero']],
            $array,
        );
    }

    public function testPull(): void {
        $array = dict['name' => 'Desk', 'price' => 100];
        $name = Arr::pull(inout $array, 'name');
        self::assertSame('Desk', $name);
        self::assertSame(dict['price' => 100], $array);

        // Only works on first level keys
        $array = dict['joe@example.com' => 'Joe', 'jane@localhost' => 'Jane'];
        $name = Arr::pull(inout $array, 'joe@example.com');
        self::assertSame('Joe', $name);
        self::assertSame(dict['jane@localhost' => 'Jane'], $array);

        // Does not work for nested keys
        $array = dict[
            'emails' => dict[
                'joe@example.com' => 'Joe',
                'jane@localhost' => 'Jane',
            ],
        ];
        $name = Arr::pull(inout $array, 'emails.joe@example.com');
        self::assertNull($name);
        self::assertSame(
            dict[
                'emails' => dict[
                    'joe@example.com' => 'Joe',
                    'jane@localhost' => 'Jane',
                ],
            ],
            $array,
        );

        // Works with int keys
        $array = dict[0 => 'First', 1 => 'Second'];
        $first = Arr::pull(inout $array, 0);
        self::assertSame('First', $first);
        self::assertSame(dict[1 => 'Second'], $array);
    }

    public function testQuery(): void {
        self::assertSame('', Arr::query(dict[]));
        self::assertSame('foo=bar', Arr::query(dict['foo' => 'bar']));
        self::assertSame(
            'foo=bar&bar=baz',
            Arr::query(dict['foo' => 'bar', 'bar' => 'baz']),
        );
        self::assertSame(
            'foo=bar&bar=1',
            Arr::query(dict['foo' => 'bar', 'bar' => true]),
        );
        self::assertSame(
            'foo=bar',
            Arr::query(dict['foo' => 'bar', 'bar' => null]),
        );
        self::assertSame(
            'foo=bar&bar=',
            Arr::query(dict['foo' => 'bar', 'bar' => '']),
        );
    }

    public function testRandom(): void {
        $random = Arr::random(vec['foo', 'bar', 'baz']);
        self::assertContains($random, vec['foo', 'bar', 'baz']);

        $random = Arr::random(vec['foo', 'bar', 'baz'], 0);
        self::assertTrue($random is vec<_>);
        self::assertCount(0, $random as vec<_>);

        $random = Arr::random(vec['foo', 'bar', 'baz'], 1);
        self::assertTrue($random is vec<_>);
        $random = $random as vec<_>;
        self::assertCount(1, $random);
        self::assertContains($random[0], vec['foo', 'bar', 'baz']);

        $random = Arr::random(vec['foo', 'bar', 'baz'], 2);
        self::assertTrue($random is vec<_>);
        $random = $random as vec<_>;
        self::assertCount(2, $random);
        self::assertContains($random[0], vec['foo', 'bar', 'baz']);
        self::assertContains($random[1], vec['foo', 'bar', 'baz']);

        // preserve keys
        $random = Arr::random(
            dict['one' => 'foo', 'two' => 'bar', 'three' => 'baz'],
            2,
            true,
        );
        self::assertTrue($random is dict<_, _>);
        $random = $random as dict<_, _>;
        self::assertCount(2, $random);
        $original = dict['one' => 'foo', 'two' => 'bar', 'three' => 'baz'];
        foreach ($random as $key => $value) {
            self::assertSame($original[$key as string], $value);
        }
    }

    public function testRandomNotIncrementingKeys(): void {
        $random =
            Arr::random(dict['foo' => 'foo', 'bar' => 'bar', 'baz' => 'baz']);
        self::assertContains($random, vec['foo', 'bar', 'baz']);
    }

    public function testRandomOnEmptyArray(): void {
        $random = Arr::random(vec[], 0);
        self::assertTrue($random is vec<_>);
        self::assertCount(0, $random as vec<_>);
    }

    public function testRandomThrowsAnErrorWhenRequestingMoreItemsThanAreAvailable(
    ): void {
        $exceptions = 0;

        try {
            Arr::random(vec[]);
        } catch (\InvalidArgumentException $_) {
            $exceptions++;
        }

        try {
            Arr::random(vec[], 1);
        } catch (\InvalidArgumentException $_) {
            $exceptions++;
        }

        try {
            Arr::random(vec[], 2);
        } catch (\InvalidArgumentException $_) {
            $exceptions++;
        }

        self::assertSame(3, $exceptions);
    }

    public function testSet(): void {
        $array = dict['products' => dict['desk' => dict['price' => 100]]];
        Arr::set(inout $array, 'products.desk.price', 200);
        self::assertEquals(
            dict['products' => dict['desk' => dict['price' => 200]]],
            $array,
        );

        // No key is given
        $array = dict['products' => dict['desk' => dict['price' => 100]]];
        Arr::set(inout $array, null, dict['price' => 300]);
        self::assertSame(dict['price' => 300], $array);

        // The key doesn't exist at the depth
        $array = dict['products' => 'desk'];
        Arr::set(inout $array, 'products.desk.price', 200);
        self::assertSame(
            dict['products' => dict['desk' => dict['price' => 200]]],
            $array,
        );

        // No corresponding key exists
        $array = dict[0 => 'products'];
        Arr::set(inout $array, 'products.desk.price', 200);
        self::assertSame(
            dict[
                0 => 'products',
                'products' => dict['desk' => dict['price' => 200]],
            ],
            $array,
        );

        $array = dict['products' => dict['desk' => dict['price' => 100]]];
        Arr::set(inout $array, 'table', 500);
        self::assertSame(
            dict[
                'products' => dict['desk' => dict['price' => 100]],
                'table' => 500,
            ],
            $array,
        );

        $array = dict['products' => dict['desk' => dict['price' => 100]]];
        Arr::set(inout $array, 'table.price', 350);
        self::assertSame(
            dict[
                'products' => dict['desk' => dict['price' => 100]],
                'table' => dict['price' => 350],
            ],
            $array,
        );

        $array = dict[];
        Arr::set(inout $array, 'products.desk.price', 200);
        self::assertSame(
            dict['products' => dict['desk' => dict['price' => 200]]],
            $array,
        );

        // Override
        $array = dict['products' => 'table'];
        Arr::set(inout $array, 'products.desk.price', 300);
        self::assertSame(
            dict['products' => dict['desk' => dict['price' => 300]]],
            $array,
        );

        $array = dict[1 => 'test'];
        self::assertEquals(dict[1 => 'hAz'], Arr::set(inout $array, 1, 'hAz'));
        self::assertEquals(dict[1 => 'hAz'], $array);
    }

    public function testShuffleProducesDifferentShuffles(): void {
        $input = self::alphabet();

        self::assertFalse(
            Arr::shuffle($input) === Arr::shuffle($input) &&
                Arr::shuffle($input) === Arr::shuffle($input),
        );
    }

    public function testShuffleActuallyShuffles(): void {
        $input = self::alphabet();

        self::assertFalse(
            Arr::shuffle($input) === $input && Arr::shuffle($input) === $input,
        );
    }

    public function testShuffleKeepsSameValues(): void {
        $input = self::alphabet();
        $shuffled = Vec\sort(Arr::shuffle($input));

        self::assertEquals($input, $shuffled);
    }

    public function testSoleReturnsFirstItemInCollectionIfOnlyOneExists(
    ): void {
        self::assertSame('foo', Arr::sole(vec['foo']));

        $array = vec[
            dict['name' => 'foo'],
            dict['name' => 'bar'],
        ];

        self::assertSame(
            dict['name' => 'foo'],
            Arr::sole($array, ($value, $_) ==> $value['name'] === 'foo'),
        );
    }

    public function testSoleThrowsExceptionIfNoItemsExist(): void {
        self::assertThrows(
            ItemNotFoundException::class,
            () ==> Arr::sole(vec['foo'], ($value, $_) ==> $value === 'baz'),
        );
    }

    public function testSoleThrowsExceptionIfMoreThanOneItemExists(): void {
        self::assertThrows(
            MultipleItemsFoundException::class,
            () ==> Arr::sole(
                vec['baz', 'foo', 'baz'],
                ($value, $_) ==> $value === 'baz',
            ),
            '2 items were found.',
        );
    }

    public function testEmptyShuffle(): void {
        self::assertSame(vec[], Arr::shuffle(vec[]));
    }

    public function testSort(): void {
        $unsorted = vec[
            dict['name' => 'Desk'],
            dict['name' => 'Chair'],
        ];

        $expected = vec[
            dict['name' => 'Chair'],
            dict['name' => 'Desk'],
        ];

        $sorted = vec(Arr::sort($unsorted));
        self::assertEquals($expected, $sorted);

        // sort with closure
        $sortedWithClosure = vec(Arr::sort(
            $unsorted,
            (mixed $value, arraykey $_): mixed ==> Arr::get($value, 'name'),
        ));
        self::assertEquals($expected, $sortedWithClosure);

        // sort with dot notation
        $sortedWithDotNotation = vec(Arr::sort($unsorted, 'name'));
        self::assertEquals($expected, $sortedWithDotNotation);
    }

    public function testSortDesc(): void {
        $unsorted = vec[
            dict['name' => 'Chair'],
            dict['name' => 'Desk'],
        ];

        $expected = vec[
            dict['name' => 'Desk'],
            dict['name' => 'Chair'],
        ];

        $sorted = vec(Arr::sortDesc($unsorted));
        self::assertEquals($expected, $sorted);

        // sort with closure
        $sortedWithClosure = vec(Arr::sortDesc(
            $unsorted,
            (mixed $value, arraykey $_): mixed ==> Arr::get($value, 'name'),
        ));
        self::assertEquals($expected, $sortedWithClosure);

        // sort with dot notation
        $sortedWithDotNotation = vec(Arr::sortDesc($unsorted, 'name'));
        self::assertEquals($expected, $sortedWithDotNotation);
    }

    public function testSortRecursive(): void {
        $array = dict[
            'users' => vec[
                dict[
                    // should sort associative arrays by keys
                    'name' => 'joe',
                    'mail' => 'joe@example.com',
                    // should sort deeply nested arrays
                    'numbers' => vec[2, 1, 0],
                ],
                dict[
                    'name' => 'jane',
                    'age' => 25,
                ],
            ],
            'repositories' => vec[
                // should use weird `sort()` behavior on arrays of arrays
                dict['id' => 1],
                dict['id' => 0],
            ],
            // should sort non-associative arrays by value
            20 => vec[2, 1, 0],
            30 => dict[
                // should sort non-incrementing numerical keys by keys
                2 => 'a',
                1 => 'b',
                0 => 'c',
            ],
        ];

        $expect = dict[
            20 => vec[0, 1, 2],
            30 => dict[
                0 => 'c',
                1 => 'b',
                2 => 'a',
            ],
            'repositories' => vec[
                dict['id' => 0],
                dict['id' => 1],
            ],
            'users' => vec[
                dict[
                    'age' => 25,
                    'name' => 'jane',
                ],
                dict[
                    'mail' => 'joe@example.com',
                    'name' => 'joe',
                    'numbers' => vec[0, 1, 2],
                ],
            ],
        ];

        self::assertEquals($expect, Arr::sortRecursive($array));
    }

    public function testSortRecursiveDesc(): void {
        $array = dict[
            'empty' => vec[],
            'nested' => dict[
                'level1' => dict[
                    'level2' => dict[
                        'level3' => vec[2, 3, 1],
                    ],
                    'values' => vec[4, 5, 6],
                ],
            ],
            'mixed' => dict[
                'a' => 1,
                2 => 'b',
                'c' => 3,
                1 => 'd',
            ],
            'numbered_index' => dict[
                1 => 'e',
                3 => 'c',
                4 => 'b',
                5 => 'a',
                2 => 'd',
            ],
        ];

        $expect = dict[
            'empty' => vec[],
            'mixed' => dict[
                'c' => 3,
                'a' => 1,
                2 => 'b',
                1 => 'd',
            ],
            'nested' => dict[
                'level1' => dict[
                    'values' => vec[6, 5, 4],
                    'level2' => dict[
                        'level3' => vec[3, 2, 1],
                    ],
                ],
            ],
            'numbered_index' => dict[
                5 => 'a',
                4 => 'b',
                3 => 'c',
                2 => 'd',
                1 => 'e',
            ],
        ];

        self::assertEquals($expect, Arr::sortRecursiveDesc($array));
    }

    public function testToCssClasses(): void {
        $classes = Arr::toCssClasses(vec[
            'font-bold',
            'mt-4',
        ]);

        self::assertSame('font-bold mt-4', $classes);

        $classes = Arr::toCssClasses(dict[
            0 => 'font-bold',
            1 => 'mt-4',
            'ml-2' => true,
            'mr-2' => false,
        ]);

        self::assertSame('font-bold mt-4 ml-2', $classes);
    }

    public function testToCssStyles(): void {
        $styles = Arr::toCssStyles(vec[
            'font-weight: bold',
            'margin-top: 4px;',
        ]);

        self::assertSame('font-weight: bold; margin-top: 4px;', $styles);

        $styles = Arr::toCssStyles(dict[
            0 => 'font-weight: bold;',
            1 => 'margin-top: 4px',
            'margin-left: 2px;' => true,
            'margin-right: 2px' => false,
        ]);

        self::assertSame(
            'font-weight: bold; margin-top: 4px; margin-left: 2px;',
            $styles,
        );
    }

    public function testWhere(): void {
        $array = vec[100, '200', 300, '400', 500];

        $array = Arr::where($array, ($value, $_) ==> $value is string);

        self::assertEquals(dict[1 => '200', 3 => '400'], $array);
    }

    public function testWhereKey(): void {
        $array = dict[10 => 1, 'foo' => 3, 20 => 2];

        $array =
            Arr::where($array, ($_, $key) ==> $key is int || \is_numeric($key));

        self::assertEquals(dict[10 => 1, 20 => 2], $array);
    }

    public function testForget(): void {
        $array = dict['products' => dict['desk' => dict['price' => 100]]];
        Arr::forget(inout $array, null);
        self::assertEquals(
            dict['products' => dict['desk' => dict['price' => 100]]],
            $array,
        );

        $array = dict['products' => dict['desk' => dict['price' => 100]]];
        Arr::forget(inout $array, vec[]);
        self::assertEquals(
            dict['products' => dict['desk' => dict['price' => 100]]],
            $array,
        );

        $array = dict['products' => dict['desk' => dict['price' => 100]]];
        Arr::forget(inout $array, 'products.desk');
        self::assertEquals(dict['products' => dict[]], $array);

        $array = dict['products' => dict['desk' => dict['price' => 100]]];
        Arr::forget(inout $array, 'products.desk.price');
        self::assertEquals(dict['products' => dict['desk' => dict[]]], $array);

        $array = dict['products' => dict['desk' => dict['price' => 100]]];
        Arr::forget(inout $array, 'products.final.price');
        self::assertEquals(
            dict['products' => dict['desk' => dict['price' => 100]]],
            $array,
        );

        $array = dict['shop' => dict['cart' => dict[150 => 0]]];
        Arr::forget(inout $array, 'shop.final.cart');
        self::assertEquals(
            dict['shop' => dict['cart' => dict[150 => 0]]],
            $array,
        );

        $array = dict[
            'products' => dict[
                'desk' =>
                    dict['price' => dict['original' => 50, 'taxes' => 60]],
            ],
        ];
        Arr::forget(inout $array, 'products.desk.price.taxes');
        self::assertEquals(
            dict[
                'products' =>
                    dict['desk' => dict['price' => dict['original' => 50]]],
            ],
            $array,
        );

        $array = dict[
            'products' => dict[
                'desk' =>
                    dict['price' => dict['original' => 50, 'taxes' => 60]],
            ],
        ];
        Arr::forget(inout $array, 'products.desk.final.taxes');
        self::assertEquals(
            dict[
                'products' => dict[
                    'desk' =>
                        dict['price' => dict['original' => 50, 'taxes' => 60]],
                ],
            ],
            $array,
        );

        $array = dict[
            'products' =>
                dict['desk' => dict['price' => 50], '' => 'something'],
        ];
        Arr::forget(
            inout $array,
            vec['products.amount.all', 'products.desk.price'],
        );
        self::assertEquals(
            dict['products' => dict['desk' => dict[], '' => 'something']],
            $array,
        );

        // Only works on first level keys
        $array = dict['joe@example.com' => 'Joe', 'jane@example.com' => 'Jane'];
        Arr::forget(inout $array, 'joe@example.com');
        self::assertEquals(dict['jane@example.com' => 'Jane'], $array);

        // Does not work for nested keys
        $array = dict[
            'emails' => dict[
                'joe@example.com' => dict['name' => 'Joe'],
                'jane@localhost' => dict['name' => 'Jane'],
            ],
        ];
        Arr::forget(
            inout $array,
            vec['emails.joe@example.com', 'emails.jane@localhost'],
        );
        self::assertEquals(
            dict['emails' => dict['joe@example.com' => dict['name' => 'Joe']]],
            $array,
        );

        $array = dict['name' => 'hAz', 1 => 'test', 2 => 'bAz'];
        Arr::forget(inout $array, 1);
        self::assertEquals(dict['name' => 'hAz', 2 => 'bAz'], $array);

        $array = dict[2 => dict[1 => 'products', 3 => 'users']];
        Arr::forget(inout $array, '2.3');
        self::assertEquals(dict[2 => dict[1 => 'products']], $array);

        // A top-level key following a "dot" key is resolved against the
        // top-level array
        $array = dict['users' => dict['name' => 'Joe', 'id' => 1], 'id' => 99];
        Arr::forget(inout $array, vec['users.name', 'id']);
        self::assertEquals(dict['users' => dict['id' => 1]], $array);

        $array = dict[
            'products' => dict['desk' => dict['price' => 100]],
            'desk' => 'top-level',
        ];
        Arr::forget(inout $array, vec['products.desk.price', 'desk']);
        self::assertEquals(dict['products' => dict['desk' => dict[]]], $array);

        // A "dot" key following a deeper "dot" key is also resolved from the
        // top level
        $array = dict[
            'a' => dict['b' => dict['c' => 1, 'e.d' => 'literal']],
            'e' => dict['d' => 3],
        ];
        Arr::forget(inout $array, vec['a.b.c', 'e.d']);
        self::assertEquals(
            dict['a' => dict['b' => dict['e.d' => 'literal']], 'e' => dict[]],
            $array,
        );
    }

    public function testFrom(): void {
        self::assertSame(dict['foo' => 'bar'], Arr::from(dict['foo' => 'bar']));
        self::assertSame(
            dict['foo' => 'bar'],
            Arr::from(new ArrTestArrayableObject()),
        );
        self::assertSame(
            dict['foo' => 'bar'],
            Arr::from(new ArrTestJsonableObject()),
        );
        self::assertSame(
            dict['foo' => 'bar'],
            Arr::from(new ArrTestJsonSerializeObject()),
        );
        self::assertSame(
            dict[0 => 'foo'],
            Arr::from(new ArrTestJsonSerializeWithScalarValueObject()),
        );

        $subject = vec[new \stdClass(), new \stdClass()];
        $items = new ArrTestTraversableAndJsonSerializableObject($subject);
        self::assertSame(dict($subject), Arr::from($items));

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> Arr::from(123),
            'Items cannot be represented by a scalar value.',
        );
    }

    public function testWrap(): void {
        $string = 'a';
        $array = vec['a'];
        $object = new \stdClass();
        self::assertEquals(dict[0 => 'a'], Arr::wrap($string));
        self::assertEquals(dict($array), Arr::wrap($array));
        self::assertEquals(dict[0 => $object], Arr::wrap($object));
        self::assertSame(dict[], Arr::wrap(null));
        self::assertEquals(dict[0 => null], Arr::wrap(vec[null]));
        self::assertEquals(
            dict[0 => null, 1 => null],
            Arr::wrap(vec[null, null]),
        );
        self::assertEquals(dict[0 => ''], Arr::wrap(''));
        self::assertEquals(dict[0 => ''], Arr::wrap(vec['']));
        self::assertEquals(dict[0 => false], Arr::wrap(false));
        self::assertEquals(dict[0 => false], Arr::wrap(vec[false]));
        self::assertEquals(dict[0 => 0], Arr::wrap(0));

        self::assertSame($object, Arr::wrap($object)[0] ?? null);
    }

    public function testSortByMany(): void {
        $unsorted = vec[
            dict['name' => 'John', 'age' => 8, 'meta' => dict['key' => 3]],
            dict['name' => 'John', 'age' => 10, 'meta' => dict['key' => 5]],
            dict['name' => 'Dave', 'age' => 10, 'meta' => dict['key' => 3]],
            dict['name' => 'John', 'age' => 8, 'meta' => dict['key' => 2]],
        ];

        // sort using keys
        $sorted = vec(Arr::sort($unsorted, vec[
            'name',
            'age',
            'meta.key',
        ]));
        self::assertEquals(
            vec[
                dict['name' => 'Dave', 'age' => 10, 'meta' => dict['key' => 3]],
                dict['name' => 'John', 'age' => 8, 'meta' => dict['key' => 2]],
                dict['name' => 'John', 'age' => 8, 'meta' => dict['key' => 3]],
                dict['name' => 'John', 'age' => 10, 'meta' => dict['key' => 5]],
            ],
            $sorted,
        );

        // sort with order
        $sortedWithOrder = vec(Arr::sort($unsorted, vec[
            'name',
            tuple('age', false),
            tuple('meta.key', true),
        ]));
        self::assertEquals(
            vec[
                dict['name' => 'Dave', 'age' => 10, 'meta' => dict['key' => 3]],
                dict['name' => 'John', 'age' => 10, 'meta' => dict['key' => 5]],
                dict['name' => 'John', 'age' => 8, 'meta' => dict['key' => 2]],
                dict['name' => 'John', 'age' => 8, 'meta' => dict['key' => 3]],
            ],
            $sortedWithOrder,
        );

        // sort using callable
        $sortedWithCallable = vec(Arr::sort($unsorted, vec[
            (mixed $a, mixed $b): int ==>
                Str\compare(Arr::string($a, 'name'), Arr::string($b, 'name')),
            (mixed $a, mixed $b): int ==>
                Arr::integer($b, 'age') <=> Arr::integer($a, 'age'),
            tuple('meta.key', true),
        ]));
        self::assertEquals(
            vec[
                dict['name' => 'Dave', 'age' => 10, 'meta' => dict['key' => 3]],
                dict['name' => 'John', 'age' => 10, 'meta' => dict['key' => 5]],
                dict['name' => 'John', 'age' => 8, 'meta' => dict['key' => 2]],
                dict['name' => 'John', 'age' => 8, 'meta' => dict['key' => 3]],
            ],
            $sortedWithCallable,
        );
    }

    public function testKeyBy(): void {
        $array = vec[
            dict['id' => '123', 'data' => 'abc'],
            dict['id' => '345', 'data' => 'def'],
            dict['id' => '498', 'data' => 'hgi'],
        ];

        self::assertEquals(
            dict[
                123 => dict['id' => '123', 'data' => 'abc'],
                345 => dict['id' => '345', 'data' => 'def'],
                498 => dict['id' => '498', 'data' => 'hgi'],
            ],
            Arr::keyBy($array, 'id'),
        );
    }

    public function testPrependKeysWith(): void {
        $array = dict[
            'id' => '123',
            'data' => '456',
            'list' => vec[1, 2, 3],
            'meta' => dict[
                'key' => 1,
            ],
        ];

        self::assertEquals(
            dict[
                'test.id' => '123',
                'test.data' => '456',
                'test.list' => vec[1, 2, 3],
                'test.meta' => dict[
                    'key' => 1,
                ],
            ],
            Arr::prependKeysWith($array, 'test.'),
        );
    }

    public function testTake(): void {
        $array = vec[1, 2, 3, 4, 5, 6];

        // Test with a positive limit, should return the first 'limit'
        // elements.
        self::assertEquals(dict[0 => 1, 1 => 2, 2 => 3], Arr::take($array, 3));

        // Test with a negative limit, should return the last 'abs(limit)'
        // elements.
        self::assertEquals(dict[0 => 4, 1 => 5, 2 => 6], Arr::take($array, -3));

        // Test with zero limit, should return an empty array.
        self::assertSame(dict[], Arr::take($array, 0));

        // Test with a limit greater than the array size, should return the
        // entire array.
        self::assertEquals(dict($array), Arr::take($array, 10));

        // Test with a negative limit greater than the array size, should
        // return the entire array.
        self::assertEquals(dict($array), Arr::take($array, -10));
    }

    public function testSelect(): void {
        $array = vec[
            dict[
                'name' => 'Taylor',
                'role' => 'Developer',
                'age' => 1,
            ],
            dict[
                'name' => 'Abigail',
                'role' => 'Infrastructure',
                'age' => 2,
            ],
        ];

        self::assertEquals(
            dict[
                0 => dict[
                    'name' => 'Taylor',
                    'age' => 1,
                ],
                1 => dict[
                    'name' => 'Abigail',
                    'age' => 2,
                ],
            ],
            Arr::select($array, vec['name', 'age']),
        );

        self::assertEquals(
            dict[
                0 => dict[
                    'name' => 'Taylor',
                ],
                1 => dict[
                    'name' => 'Abigail',
                ],
            ],
            Arr::select($array, 'name'),
        );

        self::assertEquals(
            dict[
                0 => dict[],
                1 => dict[],
            ],
            Arr::select($array, 'nonExistingKey'),
        );

        self::assertEquals(
            dict[
                0 => dict[],
                1 => dict[],
            ],
            Arr::select($array, null),
        );
    }

    public function testReject(): void {
        $array = vec[1, 2, 3, 4, 5, 6];

        // Test rejection behavior (removing even numbers)
        $result = Arr::reject($array, ($value, $_) ==> $value % 2 === 0);

        self::assertEquals(
            dict[
                0 => 1,
                2 => 3,
                4 => 5,
            ],
            $result,
        );

        // Test key preservation with associative array
        $assocArray = dict['a' => 1, 'b' => 2, 'c' => 3, 'd' => 4];

        $result = Arr::reject($assocArray, ($value, $_) ==> $value > 2);

        self::assertEquals(
            dict[
                'a' => 1,
                'b' => 2,
            ],
            $result,
        );
    }

    public function testPartition(): void {
        $array = vec['John', 'Jane', 'Greg'];

        $result =
            Arr::partition($array, ($value, $_) ==> Str\contains($value, 'J'));

        self::assertEquals(
            tuple(dict[0 => 'John', 1 => 'Jane'], dict[2 => 'Greg']),
            $result,
        );
    }

    private static function alphabet(): vec<string> {
        return Vec\map(Vec\range(\ord('a'), \ord('z')), $code ==> \chr($code));
    }

    // An iterable over the items; HHVM's ArrayIterator is not a
    // KeyedTraversable at runtime.
    private static function iterate<Tv>(
        dict<string, Tv> $items,
    ): \Generator<arraykey, Tv, void> {
        foreach ($items as $key => $value) {
            yield $key => $value;
        }
    }

    private static function emptyCursor(): \Generator<int, int, void> {
        $none = vec<int>[];
        foreach ($none as $value) {
            yield $value;
        }
    }

    private static function countingCursor(
        Ref<int> $count,
    ): \Generator<int, int, void> {
        foreach (vec[1, 2, 3, 4] as $value) {
            $count->value++;
            yield $value;
        }
    }

    private static function products(): \Generator<int, string, void> {
        yield 'Laptop';
        yield 'Monitor';
        yield 'Keyboard';
        yield 'Mouse';
    }
}

final class ArrTestArrayableObject
    implements \Illuminate\Contracts\Support\Arrayable<string, string> {
    public function toArray(): dict<string, string> {
        return dict['foo' => 'bar'];
    }
}

final class ArrTestJsonableObject
    implements \Illuminate\Contracts\Support\Jsonable {
    public function toJson(int $options = 0): string {
        return '{"foo":"bar"}';
    }
}

final class ArrTestJsonSerializeObject implements \JsonSerializable {
    public function jsonSerialize(): mixed {
        return dict['foo' => 'bar'];
    }
}

final class ArrTestJsonSerializeWithScalarValueObject
    implements \JsonSerializable {
    public function jsonSerialize(): mixed {
        return 'foo';
    }
}

final class ArrTestTraversableAndJsonSerializableObject
    implements \IteratorAggregate<mixed>, \JsonSerializable {
    public function __construct(public vec<mixed> $items = vec[]) {}

    public function getIterator(): \HH\Iterator<mixed> {
        return new \ArrayIterator($this->items);
    }

    public function jsonSerialize(): mixed {
        return \json_decode(\json_encode($this->items) as string, true);
    }
}

<<__EntryPoint>>
async function laravel_support_arr_test(): Awaitable<void> {
    await (new SupportArrTest())->run();
}
