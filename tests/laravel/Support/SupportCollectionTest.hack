namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Support\{
    Collection,
    HtmlString,
    ItemNotFoundException,
    LazyCollection,
    MultipleItemsFoundException,
    Stringable,
};
use namespace HH\Lib\{Math, Str, Vec};

/**
 * Port of laravel/framework tests/Support/SupportCollectionTest.php, the
 * Collection side of its [Collection, LazyCollection] data provider
 * (LazyCollection has its own port).
 *
 * Within ported tests: all() returns a dict, so expected arrays are dicts
 * and assertEquals becomes assertSame where the values are exact (avg()
 * returns a float, so it keeps assertEquals). Key names and dot paths are
 * accessor callbacks, and where() and firstWhere() take (accessor, value,
 * operator); the key/operator/value forms of sole, firstOrFail, hasSole,
 * hasMany, every, partition and some become where() or callbacks. contains,
 * doesntContain, search, before and after take values, so their callback
 * forms use some() and searchUsing(); skipUntil, skipWhile, takeUntil,
 * takeWhile, reject, unique, getOrPut, sortBy and the aggregates take
 * callbacks, so their value and key forms use callbacks. Callbacks take the
 * arguments Laravel passes, as Hack checks closure arity; spread callbacks
 * take mixed...; 'strcasecmp' and 'strnatcasecmp' are closures. Collections
 * passed where the port takes a KeyedContainer or KeyedTraversable (merge,
 * mergeRecursive, replace, replaceRecursive, union, diffKeys, diffAssoc,
 * intersectAssoc, intersectByKeys) are passed as ->all(), and spread
 * collections as vec(); forget, has and hasAny are variadic, so arrays are
 * spread. (object) casts become small classes or shapes, mocked Arrayable and
 * JsonSerializable items become small classes, and toJson, toPrettyJson and
 * __toString encode real items. PHP's pure enums are string-backed enums,
 * as Hack enums need a base type. ArrayAccess syntax is offsetGet,
 * offsetSet, offsetExists and offsetUnset, and $c[] = is push(). times()
 * takes a callback. The when, unless, whenEmpty and related callbacks push
 * onto the collection, as Conditionable returns the instance rather than
 * the callback's result. groupBy keys stay as the callback returns them
 * ('1' stays a string), countBy's bool keys are written as 1 and 0, zip
 * rows are vecs, search returns null when nothing is found, prepend with a
 * key needs an int-accepting key type and '' stands for the null key,
 * fromJson throws on decode errors (Laravel returns an empty collection),
 * combine with mismatched counts throws an InvariantException (ValueError
 * in PHP), mapInto and pipeInto take factory callbacks, whereBetween and
 * whereNotBetween take the bounds as a vec, and getIterator() returns a
 * keyed generator (Laravel's is an ArrayIterator).
 *
 * Left out:
 * - testHigherOrderKeyBy, testHigherOrderUnique, testHigherOrderFilter,
 *   testHigherOrderSole, testTakeUntilCanBeProxied,
 *   testTakeWhileCanBeProxied, testHigherOrderCollectionGroupBy,
 *   testHigherOrderCollectionMap, testHigherOrderCollectionMapFromArrays,
 *   testHigherOrderCollectionStaticCall, testHigherOrderPartition,
 *   testHigherOrderWhenAndUnless, testHigherOrderWhenAndUnlessWithProxy,
 *   testHighOrderPercentage,
 *   testItThrowsExceptionWhenTryingToAccessNoProxyProperty and the
 *   ->hasSole->verified style cases of other tests: no higher-order
 *   proxies.
 * - testMacroable, testCanAddMethodsToProxy: no macros.
 * - testCachingIterator: HHVM has no CachingIterator.
 * - testGetArrayableItems: it calls the protected helper through
 *   reflection.
 * - testDump: no VarDumper handler.
 * - testLazyCollectionSoleThrowsExceptionWhenItemsHaveTheSameKey,
 *   testLazyCollectionSoleFiltersUsingOriginalKeys: LazyCollection only.
 * - testMakeMethod, testConstructMethod, testConstructMakeFromObject,
 *   testConstructMethodFromObject, testConstructMethodFromWeakMap,
 *   testCollectionFromTraversable, testCollectionFromTraversableWithKeys,
 *   testCollectionFromEnum, testCollectionFromBackedEnum and the scalar
 *   cases of testCollectionIsConstructed: the constructor and make() take
 *   a KeyedTraversable.
 * - testMergeNull, testMergeRecursiveNull, testReplaceNull,
 *   testReplaceRecursiveNull, testUnionNull, testDiffNull,
 *   testDiffUsingWithNull, testIntersectNull, testIntersectUsingWithNull,
 *   testIntersectAssocWithNull, testIntersectAssocUsingWithNull,
 *   testIntersectByKeysNull and the null cases of only, except and select:
 *   the arguments are not nullable.
 * - testGetOrPutWithNoKey, testPutWithNoKey, testGetWithNullReturnsNull,
 *   testGroupByNull, testKeyByNull: keys are arraykeys, never null.
 * - testPopReturnsAndRemovesLastXItemsInCollection,
 *   testShiftReturnsAndRemovesFirstXItemsInCollection,
 *   testShiftManyReturnsEmptyCollectionOnEmptyCollection: pop() and shift()
 *   take no count.
 * - testRandomOnEmptyCollection,
 *   testRandomThrowsAnExceptionUsingAmountBiggerThanCollectionSize and the
 *   count cases of testRandom: random() takes no count.
 * - testTakeUntilUsingValue, testTakeWhileUsingValue and the value forms
 *   of skipUntil, skipWhile and reject: these take callbacks only.
 * - testContainsWithOperator and the key and callback forms of contains,
 *   doesntContain, doesntContainStrict and containsStrict: these take a
 *   value only.
 * - testGetWithCallbackAsDefaultValue: get() takes a value default.
 * - testSortByCallableString, testSortByCallableStringDesc, testSortByMany,
 *   testSortByManyWithNumericFlagComparesFractionalValues,
 *   testNaturalSortByManyWithNull and the SORT_NATURAL cases of testSort
 *   and testSortDesc: sortBy takes one accessor and a direction, and sort
 *   flags are not supported.
 * - testGroupByClosureWhereItemsHaveMultipleGroups,
 *   testGroupByClosureWhereItemsHaveMultipleGroupsPreservingKeys,
 *   testGroupByMultiLevelAndClosurePreservingKeys: groupBy takes one
 *   callback returning one arraykey.
 * - testGroupByAttributeWithStringableKey, testKeyByObject: objects are not
 *   cast to keys.
 * - testWrapWithCollectionSubclass, testNewInstanceIsUsedByCollectionMethods,
 *   testStaticFactoryMethodsForwardExtraArguments: operations build base
 *   Collections.
 * - testPluckWithArrayAndObjectValues, testPluckWithArrayAccessValues,
 *   testSelectWithArrayAccess, testSelectWithObjects,
 *   testGetPluckValueWithAccessors, testChunkByWithDotNotation,
 *   testValueWithObjects, testImplodeModels: object properties, ArrayAccess
 *   objects and models are not read through key names.
 * - testPullRemovesItemFromNestedCollection: pull() takes a key, not a dot
 *   path.
 * - The missing-key cases of testValueWithNegativeValue: value() reads the
 *   first item through its accessor, which cannot tell a missing key.
 * - testReduceSpreadThrowsAnExceptionIfReducerDoesNotReturnAnArray: the
 *   reducer's return type is checked.
 * - testModeOnCollectionWithFloats: mode() returns arraykeys.
 * - The bool case of testCountByStandalone: countBy() without a callback
 *   needs arraykey values.
 * - The object case of testDuplicates: loose comparison compares objects by
 *   identity (PHP's == compares their properties).
 * - The class-list case of testWhereInstanceOf: whereInstanceOf takes one
 *   class. The assertIsInt case of testGettingAvgItemsFromCollection: avg()
 *   returns a float.
 */
final class SupportCollectionTest extends TestCase {

    public function testFirstReturnsFirstItemInCollection(): void {
        $c = new Collection(vec['foo', 'bar']);
        self::assertSame('foo', $c->first());
    }

    public function testFirstWithCallback(): void {
        $data = new Collection(vec['foo', 'bar', 'baz']);
        $result = $data->first(($value, $_) ==> $value === 'bar');
        self::assertSame('bar', $result);
    }

    public function testFirstWithCallbackAndDefault(): void {
        $data = new Collection(vec['foo', 'bar']);
        $result = $data->first(($value, $_) ==> $value === 'baz', 'default');
        self::assertSame('default', $result);
    }

    public function testFirstWithDefaultAndWithoutCallback(): void {
        $data = new Collection(vec[]);
        $result = $data->first(null, 'default');
        self::assertSame('default', $result);

        $data = new Collection(vec['foo', 'bar']);
        $result = $data->first(null, 'default');
        self::assertSame('foo', $result);
    }

    public function testSoleReturnsFirstItemInCollectionIfOnlyOneExists(
    ): void {
        $collection = new Collection(vec[
            dict['name' => 'foo'],
            dict['name' => 'bar'],
        ]);

        self::assertSame(
            dict['name' => 'foo'],
            $collection->where($x ==> $x['name'], 'foo')->sole(),
        );
        self::assertSame(
            dict['name' => 'foo'],
            $collection->sole(($x, $_) ==> $x['name'] === 'foo'),
        );
    }

    public function testSoleThrowsExceptionIfNoItemsExist(): void {
        $collection = new Collection(vec[
            dict['name' => 'foo'],
            dict['name' => 'bar'],
        ]);

        self::assertThrows(
            ItemNotFoundException::class,
            () ==> $collection->where($x ==> $x['name'], 'INVALID')->sole(),
        );
    }

    public function testSoleThrowsExceptionIfMoreThanOneItemExists(): void {
        $collection = new Collection(vec[
            dict['name' => 'foo'],
            dict['name' => 'foo'],
            dict['name' => 'bar'],
        ]);

        try {
            $collection->where($x ==> $x['name'], 'foo')->sole();
            self::fail('Expected MultipleItemsFoundException');
        } catch (MultipleItemsFoundException $e) {
            self::assertSame(2, $e->getCount());
        }
    }

    public function testSoleReturnsFirstItemInCollectionIfOnlyOneExistsWithCallback(
    ): void {
        $data = new Collection(vec['foo', 'bar', 'baz']);
        $result = $data->sole(($value, $_) ==> $value === 'bar');
        self::assertSame('bar', $result);
    }

    public function testSoleThrowsExceptionIfNoItemsExistWithCallback(): void {
        $data = new Collection(vec['foo', 'bar', 'baz']);

        self::assertThrows(
            ItemNotFoundException::class,
            () ==> $data->sole(($value, $_) ==> $value === 'invalid'),
        );
    }

    public function testSoleThrowsExceptionIfMoreThanOneItemExistsWithCallback(
    ): void {
        $data = new Collection(vec['foo', 'bar', 'bar']);

        try {
            $data->sole(($value, $_) ==> $value === 'bar');
            self::fail('Expected MultipleItemsFoundException');
        } catch (MultipleItemsFoundException $e) {
            self::assertSame(2, $e->getCount());
        }
    }

    public function testHasSole(): void {
        $collection = new Collection(vec[
            dict['age' => 2],
            dict['age' => 3],
        ]);

        self::assertFalse($collection->hasSole());
        self::assertFalse($collection->where($x ==> $x['age'], 1)->hasSole());
        self::assertTrue($collection->where($x ==> $x['age'], 2)->hasSole());

        self::assertFalse($collection->hasSole(($_, $_) ==> true));
        self::assertFalse($collection->hasSole(($_, $_) ==> false));
        self::assertTrue(
            $collection->hasSole(($item, $_) ==> $item['age'] === 2),
        );

        self::assertFalse(
            $collection->where($x ==> $x['age'], 1, '>')->hasSole(),
        );
        self::assertFalse(
            $collection->where($x ==> $x['age'], 1, '<')->hasSole(),
        );
    }

    public function testHasMany(): void {
        $collection = new Collection(vec[
            dict['age' => 2],
            dict['age' => 3],
        ]);

        self::assertTrue($collection->hasMany());
        self::assertFalse($collection->where($x ==> $x['age'], 1)->hasMany());
        self::assertFalse($collection->where($x ==> $x['age'], 2)->hasMany());

        self::assertTrue($collection->hasMany(($_, $_) ==> true));
        self::assertFalse($collection->hasMany(($_, $_) ==> false));
        self::assertFalse(
            $collection->hasMany(($item, $_) ==> $item['age'] === 2),
        );

        self::assertTrue(
            $collection->where($x ==> $x['age'], 1, '>')->hasMany(),
        );
        self::assertFalse(
            $collection->where($x ==> $x['age'], 1, '<')->hasMany(),
        );
    }

    public function testFirstOrFailReturnsFirstItemInCollection(): void {
        $collection = new Collection(vec[
            dict['name' => 'foo'],
            dict['name' => 'bar'],
        ]);

        self::assertSame(
            dict['name' => 'foo'],
            $collection->where($x ==> $x['name'], 'foo')->firstOrFail(),
        );
        self::assertSame(
            dict['name' => 'foo'],
            $collection->firstOrFail(($x, $_) ==> $x['name'] === 'foo'),
        );
    }

    public function testFirstOrFailThrowsExceptionIfNoItemsExist(): void {
        $collection = new Collection(vec[
            dict['name' => 'foo'],
            dict['name' => 'bar'],
        ]);

        self::assertThrows(
            ItemNotFoundException::class,
            () ==>
                $collection->where($x ==> $x['name'], 'INVALID')->firstOrFail(),
        );
    }

    public function testFirstOrFailDoesntThrowExceptionIfMoreThanOneItemExists(
    ): void {
        $collection = new Collection(vec[
            dict['name' => 'foo'],
            dict['name' => 'foo'],
            dict['name' => 'bar'],
        ]);

        self::assertSame(
            dict['name' => 'foo'],
            $collection->where($x ==> $x['name'], 'foo')->firstOrFail(),
        );
    }

    public function testFirstOrFailReturnsFirstItemInCollectionIfOnlyOneExistsWithCallback(
    ): void {
        $data = new Collection(vec['foo', 'bar', 'baz']);
        $result = $data->firstOrFail(($value, $_) ==> $value === 'bar');
        self::assertSame('bar', $result);
    }

    public function testFirstOrFailThrowsExceptionIfNoItemsExistWithCallback(
    ): void {
        $data = new Collection(vec['foo', 'bar', 'baz']);

        self::assertThrows(
            ItemNotFoundException::class,
            () ==> $data->firstOrFail(($value, $_) ==> $value === 'invalid'),
        );
    }

    public function testFirstOrFailDoesntThrowExceptionIfMoreThanOneItemExistsWithCallback(
    ): void {
        $data = new Collection(vec['foo', 'bar', 'bar']);

        self::assertSame(
            'bar',
            $data->firstOrFail(($value, $_) ==> $value === 'bar'),
        );
    }

    public function testFirstOrFailStopsIteratingAtFirstMatch(): void {
        $data = new Collection(vec<(function(): bool)>[
            () ==> false,
            () ==> true,
            () ==> {
                throw new \Exception();
            },
        ]);

        self::assertNotNull(
            $data->firstOrFail(
                ((function(): bool) $callback, int $_) ==> $callback(),
            ),
        );
    }

    public function testFirstWhere(): void {
        $data = new Collection(vec<dict<string, string>>[
            dict['material' => 'paper', 'type' => 'book'],
            dict['material' => 'rubber', 'type' => 'gasket'],
        ]);

        self::assertSame(
            'book',
            (
                $data->firstWhere($x ==> $x['material'], 'paper') as nonnull
            )['type'],
        );
        self::assertSame(
            'gasket',
            (
                $data->firstWhere($x ==> $x['material'], 'rubber') as nonnull
            )['type'],
        );
        self::assertNull(
            $data->firstWhere($x ==> $x['material'], 'nonexistent'),
        );
        self::assertNull(
            $data->firstWhere($x ==> idx($x, 'nonexistent'), 'key'),
        );

        self::assertSame(
            'book',
            (
                $data->firstWhere($value ==> $value['material'] === 'paper')
                    as nonnull
            )['type'],
        );
        self::assertSame(
            'gasket',
            (
                $data->firstWhere($value ==> $value['material'] === 'rubber')
                    as nonnull
            )['type'],
        );
        self::assertNull(
            $data->firstWhere($value ==> $value['material'] === 'nonexistent'),
        );
        self::assertNull(
            $data->firstWhere($value ==> idx($value, 'nonexistent') === 'key'),
        );
    }

    public function testFirstWhereUsingEnum(): void {
        $data = new Collection(vec[
            dict['id' => 1, 'name' => StaffEnum::Taylor],
            dict['id' => 2, 'name' => StaffEnum::Joe],
            dict['id' => 3, 'name' => StaffEnum::James],
        ]);

        self::assertSame(
            1,
            ($data->firstWhere($x ==> $x['name'], 'Taylor') as nonnull)['id'],
        );
        self::assertSame(
            2,
            (
                $data->firstWhere($x ==> $x['name'], StaffEnum::Joe) as nonnull
            )['id'],
        );
        self::assertSame(
            3,
            (
                $data->firstWhere($x ==> $x['name'], StaffEnum::James)
                    as nonnull
            )['id'],
        );
    }

    public function testLastReturnsLastItemInCollection(): void {
        $c = new Collection(vec['foo', 'bar']);
        self::assertSame('bar', $c->last());

        $c = new Collection(vec[]);
        self::assertNull($c->last());
    }

    public function testLastWithCallback(): void {
        $data = new Collection(vec[100, 200, 300]);
        $result = $data->last(($value, $_) ==> $value < 250);
        self::assertEquals(200, $result);

        $result = $data->last(($_, $key) ==> $key < 2);
        self::assertEquals(200, $result);

        $result = $data->last(($value, $_) ==> $value > 300);
        self::assertNull($result);
    }

    public function testLastWithCallbackAndDefault(): void {
        $data = new Collection(vec['foo', 'bar']);
        $result = $data->last(($value, $_) ==> $value === 'baz', 'default');
        self::assertSame('default', $result);

        $data = new Collection(vec['foo', 'bar', 'Bar']);
        $result = $data->last(($value, $_) ==> $value === 'bar', 'default');
        self::assertSame('bar', $result);
    }

    public function testLastWithDefaultAndWithoutCallback(): void {
        $data = new Collection(vec[]);
        $result = $data->last(null, 'default');
        self::assertSame('default', $result);
    }

    public function testPopReturnsAndRemovesLastItemInCollection(): void {
        $c = new Collection(vec['foo', 'bar']);

        self::assertSame('bar', $c->pop());
        self::assertSame('foo', $c->first());
    }

    public function testShiftReturnsAndRemovesFirstItemInCollection(): void {
        $data = new Collection(vec['Taylor', 'Otwell']);

        self::assertSame('Taylor', $data->shift());
        self::assertSame('Otwell', $data->first());
        self::assertSame('Otwell', $data->shift());
        self::assertNull($data->first());
    }

    public function testShiftReturnsNullOnEmptyCollection(): void {
        $itemFoo = new CollectionTestTextItem('f');
        $itemBar = new CollectionTestTextItem('x');

        $items =
            new Collection(vec<CollectionTestTextItem>[$itemFoo, $itemBar]);

        $foo = $items->shift();
        $bar = $items->shift();

        self::assertSame('f', $foo?->text);
        self::assertSame('x', $bar?->text);
        self::assertNull($items->shift());
    }

    public function testSliding(): void {
        $times = (int $n) ==> Collection::times($n, $i ==> $i);

        // Default parameters: $size = 2, $step = 1
        self::assertSame(dict[], $times(0)->sliding()->toArray());
        self::assertSame(dict[], $times(1)->sliding()->toArray());
        self::assertSame(
            dict[0 => dict[0 => 1, 1 => 2]],
            $times(2)->sliding()->toArray(),
        );
        self::assertSame(
            dict[0 => dict[0 => 1, 1 => 2], 1 => dict[0 => 2, 1 => 3]],
            $times(3)->sliding()->map(($c, $_) ==> $c->values())->toArray(),
        );

        // Custom step: $size = 2, $step = 3
        self::assertSame(dict[], $times(1)->sliding(2, 3)->toArray());
        self::assertSame(
            dict[0 => dict[0 => 1, 1 => 2]],
            $times(2)->sliding(2, 3)->toArray(),
        );
        self::assertSame(
            dict[0 => dict[0 => 1, 1 => 2]],
            $times(3)->sliding(2, 3)->toArray(),
        );
        self::assertSame(
            dict[0 => dict[0 => 1, 1 => 2]],
            $times(4)->sliding(2, 3)->toArray(),
        );
        self::assertSame(
            dict[0 => dict[0 => 1, 1 => 2], 1 => dict[0 => 4, 1 => 5]],
            $times(5)->sliding(2, 3)->map(($c, $_) ==> $c->values())->toArray(),
        );

        // Custom size: $size = 3, $step = 1
        self::assertSame(dict[], $times(2)->sliding(3)->toArray());
        self::assertSame(
            dict[0 => dict[0 => 1, 1 => 2, 2 => 3]],
            $times(3)->sliding(3)->toArray(),
        );
        self::assertSame(
            dict[
                0 => dict[0 => 1, 1 => 2, 2 => 3],
                1 => dict[0 => 2, 1 => 3, 2 => 4],
            ],
            $times(4)->sliding(3)->map(($c, $_) ==> $c->values())->toArray(),
        );

        // Custom size and custom step: $size = 3, $step = 2
        self::assertSame(dict[], $times(2)->sliding(3, 2)->toArray());
        self::assertSame(
            dict[0 => dict[0 => 1, 1 => 2, 2 => 3]],
            $times(3)->sliding(3, 2)->toArray(),
        );
        self::assertSame(
            dict[0 => dict[0 => 1, 1 => 2, 2 => 3]],
            $times(4)->sliding(3, 2)->toArray(),
        );
        self::assertSame(
            dict[
                0 => dict[0 => 1, 1 => 2, 2 => 3],
                1 => dict[0 => 3, 1 => 4, 2 => 5],
            ],
            $times(5)->sliding(3, 2)->map(($c, $_) ==> $c->values())->toArray(),
        );
        self::assertSame(
            dict[
                0 => dict[0 => 1, 1 => 2, 2 => 3],
                1 => dict[0 => 3, 1 => 4, 2 => 5],
            ],
            $times(6)->sliding(3, 2)->map(($c, $_) ==> $c->values())->toArray(),
        );

        // Ensure keys are preserved, and inner chunks are also collections
        $chunks = $times(3)->sliding();

        self::assertSame(
            dict[0 => dict[0 => 1, 1 => 2], 1 => dict[1 => 2, 2 => 3]],
            $chunks->toArray(),
        );

        self::assertInstanceOf(Collection::class, $chunks);
        self::assertInstanceOf(Collection::class, $chunks->first());
        self::assertInstanceOf(Collection::class, $chunks->skip(1)->first());

        try {
            $times(5)->sliding(0, 1)->toArray();
            self::fail('Expected InvalidArgumentException for size = 0');
        } catch (\InvalidArgumentException $e) {
            self::assertSame(
                'Size value must be at least 1.',
                $e->getMessage(),
            );
        }

        try {
            $times(5)->sliding(-1, 1)->toArray();
            self::fail('Expected InvalidArgumentException for size = -1');
        } catch (\InvalidArgumentException $e) {
            self::assertSame(
                'Size value must be at least 1.',
                $e->getMessage(),
            );
        }

        try {
            $times(5)->sliding(2, 0)->toArray();
            self::fail('Expected InvalidArgumentException for step = 0');
        } catch (\InvalidArgumentException $e) {
            self::assertSame(
                'Step value must be at least 1.',
                $e->getMessage(),
            );
        }

        try {
            $times(5)->sliding(2, -1)->toArray();
            self::fail('Expected InvalidArgumentException for step = -1');
        } catch (\InvalidArgumentException $e) {
            self::assertSame(
                'Step value must be at least 1.',
                $e->getMessage(),
            );
        }
    }

    public function testEmptyCollectionIsEmpty(): void {
        $c = new Collection();

        self::assertTrue($c->isEmpty());
    }

    public function testEmptyCollectionIsNotEmpty(): void {
        $c = new Collection(vec['foo', 'bar']);

        self::assertFalse($c->isEmpty());
        self::assertTrue($c->isNotEmpty());
    }

    public function testCollectionIsConstructed(): void {
        $data = new Collection();
        self::assertEmpty($data->all());
    }

    public function testSkipMethod(): void {
        $data = new Collection(vec[1, 2, 3, 4, 5, 6]);

        // Total items to skip is smaller than collection length
        self::assertSame(dict[0 => 5, 1 => 6], $data->skip(4)->values()->all());

        // Total items to skip is more than collection length
        self::assertSame(dict[], $data->skip(10)->values()->all());
    }

    public function testSkipUntil(): void {
        $data = new Collection(vec[1, 1, 2, 2, 3, 3, 4, 4]);

        // Item at the beginning of the collection
        $data = $data->skipUntil(($value, $_) ==> $value <= 1)->values();

        self::assertSame(dict(vec[1, 1, 2, 2, 3, 3, 4, 4]), $data->all());

        // Item at the middle of the collection
        $data = $data->skipUntil(($value, $_) ==> $value >= 3)->values();

        self::assertSame(dict(vec[3, 3, 4, 4]), $data->all());

        // Item not in the collection
        $data = $data->skipUntil(($value, $_) ==> $value >= 5)->values();

        self::assertSame(dict[], $data->all());
    }

    public function testSkipWhile(): void {
        $data = new Collection(vec[1, 1, 2, 2, 3, 3, 4, 4]);

        // Item not in the collection
        $data = $data->skipWhile(($value, $_) ==> $value >= 5)->values();

        self::assertSame(dict(vec[1, 1, 2, 2, 3, 3, 4, 4]), $data->all());

        // Item in the collection but not at the beginning
        $data = $data->skipWhile(($value, $_) ==> $value >= 2)->values();

        self::assertSame(dict(vec[1, 1, 2, 2, 3, 3, 4, 4]), $data->all());

        // Item at the beginning of the collection
        $data = $data->skipWhile(($value, $_) ==> $value < 3)->values();

        self::assertSame(dict(vec[3, 3, 4, 4]), $data->all());
    }

    public function testToArrayCallsToArrayOnEachItemInCollection(): void {
        $item1 = new CollectionTestArrayable(dict['foo' => 'array']);
        $item2 = new CollectionTestArrayable(dict['bar' => 'array']);
        $c = new Collection(vec[$item1, $item2]);
        $results = $c->toArray();

        self::assertSame(
            dict[0 => dict['foo' => 'array'], 1 => dict['bar' => 'array']],
            $results,
        );
    }

    public function testLazyReturnsLazyCollection(): void {
        $data = new Collection(vec[1, 2, 3, 4, 5]);

        $lazy = $data->lazy();

        $data->add(6);

        self::assertInstanceOf(LazyCollection::class, $lazy);
        self::assertSame(dict(vec[1, 2, 3, 4, 5]), $lazy->all());
    }

    public function testJsonSerializeCallsToArrayOrJsonSerializeOnEachItemInCollection(
    ): void {
        $item1 = new CollectionTestJsonSerializeToString();
        $item2 = new CollectionTestArrayable(dict['bar' => 'array']);
        $c = new Collection(vec<mixed>[$item1, $item2]);
        $results = $c->jsonSerialize();

        self::assertSame(vec['foobar', dict['bar' => 'array']], $results);
    }

    public function testToJsonEncodesTheJsonSerializeResult(): void {
        $c = new Collection(vec['foo']);
        $results = $c->toJson();
        self::assertSame(\json_encode(vec['foo']), $results);
    }

    public function testToPrettyJsonEncodesTheJsonSerializeResult(): void {
        $c = new Collection(dict['foo' => 'bar', 'baz' => 'qux']);
        $results = $c->toPrettyJson();
        $expected = \json_encode(
            dict['foo' => 'bar', 'baz' => 'qux'],
            \JSON_PRETTY_PRINT,
        );
        self::assertSame($expected, $results);
        self::assertStringContainsString("\n", $results);
        self::assertStringContainsString('    ', $results);
    }

    public function testCastingToStringJsonEncodesTheToArrayResult(): void {
        $c = new Collection(vec['foo']);

        self::assertSame(\json_encode(vec['foo']), $c->__toString());
    }

    public function testOffsetAccess(): void {
        $c = new Collection(dict['name' => 'taylor']);
        self::assertSame('taylor', $c->offsetGet('name'));
        $c->offsetSet('name', 'dayle');
        self::assertSame('dayle', $c->offsetGet('name'));
        self::assertTrue($c->offsetExists('name'));
        $c->offsetUnset('name');
        self::assertFalse($c->offsetExists('name'));
    }

    public function testArrayAccessOffsetExists(): void {
        $c = new Collection(vec['foo', 'bar', null]);
        self::assertTrue($c->offsetExists(0));
        self::assertTrue($c->offsetExists(1));
        self::assertFalse($c->offsetExists(2));
    }

    public function testBehavesLikeAnArrayWithArrayAccess(): void {
        // indexed array
        $input = vec['foo', null];
        $c = new Collection($input);
        // existing value
        self::assertSame(isset($input[0]), $c->offsetExists(0));
        // existing but null value
        self::assertSame(isset($input[1]), $c->offsetExists(1));
        // non-existing value
        self::assertFalse($c->offsetExists(1000));
        self::assertSame($input[0], $c->offsetGet(0));
        self::assertSame($input[1], $c->offsetGet(1));

        // associative array
        $input = dict['k1' => 'foo', 'k2' => null];
        $c = new Collection($input);
        // existing value
        self::assertSame(isset($input['k1']), $c->offsetExists('k1'));
        self::assertSame(isset($input['k2']), $c->offsetExists('k2'));
        // non-existing value
        self::assertFalse($c->offsetExists('k3'));
        self::assertSame($input['k1'], $c->offsetGet('k1'));
        self::assertSame($input['k2'], $c->offsetGet('k2'));
    }

    public function testArrayAccessOffsetGet(): void {
        $c = new Collection(vec['foo', 'bar']);
        self::assertSame('foo', $c->offsetGet(0));
        self::assertSame('bar', $c->offsetGet(1));
    }

    public function testArrayAccessOffsetSet(): void {
        $c = new Collection(vec['foo', 'foo']);

        $c->offsetSet(1, 'bar');
        self::assertSame('bar', $c->offsetGet(1));

        $c->push('qux');
        self::assertSame('qux', $c->offsetGet(2));
    }

    public function testArrayAccessOffsetUnset(): void {
        $c = new Collection(vec['foo', 'bar']);

        $c->offsetUnset(1);
        self::assertFalse($c->offsetExists(1));
    }

    public function testForgetSingleKey(): void {
        $c = new Collection(vec['foo', 'bar']);
        $c = $c->forget(0)->all();
        self::assertFalse(isset($c[0]));
        self::assertTrue(isset($c[1]));

        $c = new Collection(dict['foo' => 'bar', 'baz' => 'qux']);
        $c = $c->forget('foo')->all();
        self::assertFalse(isset($c['foo']));
        self::assertTrue(isset($c['baz']));
    }

    public function testForgetArrayOfKeys(): void {
        $c = new Collection(vec['foo', 'bar', 'baz']);
        $c = $c->forget(0, 2)->all();
        self::assertFalse(isset($c[0]));
        self::assertFalse(isset($c[2]));
        self::assertTrue(isset($c[1]));

        $c = new Collection(
            dict['name' => 'taylor', 'foo' => 'bar', 'baz' => 'qux'],
        );
        $c = $c->forget(...vec['foo', 'baz'])->all();
        self::assertFalse(isset($c['foo']));
        self::assertFalse(isset($c['baz']));
        self::assertTrue(isset($c['name']));
    }

    public function testForgetCollectionOfKeys(): void {
        $c = new Collection(vec['foo', 'bar', 'baz']);
        $c = $c->forget(...vec(Collection::make(vec[0, 2])))->all();
        self::assertFalse(isset($c[0]));
        self::assertFalse(isset($c[2]));
        self::assertTrue(isset($c[1]));

        $c = new Collection(
            dict['name' => 'taylor', 'foo' => 'bar', 'baz' => 'qux'],
        );
        $c = $c->forget(...vec(Collection::make(vec['foo', 'baz'])))->all();
        self::assertFalse(isset($c['foo']));
        self::assertFalse(isset($c['baz']));
        self::assertTrue(isset($c['name']));
    }

    public function testCountable(): void {
        $c = new Collection(vec['foo', 'bar']);
        self::assertCount(2, $c);
    }

    public function testCountByStandalone(): void {
        $c = new Collection(vec['foo', 'foo', 'foo', 'bar', 'bar', 'foobar']);
        self::assertSame(
            dict['foo' => 3, 'bar' => 2, 'foobar' => 1],
            $c->countBy()->all(),
        );

        $c = new Collection(vec[1, 5, 1, 5, 5, 1]);
        self::assertSame(dict[1 => 3, 5 => 3], $c->countBy()->all());

        $c = new Collection(
            vec[StaffEnum::James, StaffEnum::Joe, StaffEnum::Taylor],
        );
        self::assertSame(
            dict['James' => 1, 'Joe' => 1, 'Taylor' => 1],
            $c->countBy()->all(),
        );
    }

    public function testCountByWithKey(): void {
        $c = new Collection(vec[
            dict['key' => 'a'],
            dict['key' => 'a'],
            dict['key' => 'a'],
            dict['key' => 'a'],
            dict['key' => 'b'],
            dict['key' => 'b'],
            dict['key' => 'b'],
        ]);
        self::assertSame(
            dict['a' => 4, 'b' => 3],
            $c->countBy(($x, $_) ==> $x['key'])->all(),
        );

        $c = new Collection(vec[
            dict['key' => CollectionTestBackedEnum::A],
            dict['key' => CollectionTestBackedEnum::B],
            dict['key' => CollectionTestBackedEnum::B],
        ]);
        self::assertSame(
            dict[1 => 1, 2 => 2],
            $c->countBy(($x, $_) ==> $x['key'])->all(),
        );
    }

    public function testCountableByWithCallback(): void {
        $c = new Collection(vec['alice', 'aaron', 'bob', 'carla']);
        self::assertSame(
            dict['a' => 2, 'b' => 1, 'c' => 1],
            $c->countBy(($name, $_) ==> Str\slice($name, 0, 1))->all(),
        );

        $c = new Collection(vec[1, 2, 3, 4, 5]);
        self::assertSame(
            dict[0 => 3, 1 => 2],
            $c->countBy(($i, $_) ==> $i % 2 === 0 ? 1 : 0)->all(),
        );

        $c = new Collection(vec['A', 'A', 'B', 'A']);
        self::assertSame(
            dict['A' => 3, 'B' => 1],
            $c->countBy(($i, $_) ==> CollectionTestStringBackedEnum::assert($i))
                ->all(),
        );
    }

    public function testAdd(): void {
        $c = new Collection(vec<mixed>[]);
        self::assertSame(dict[0 => 1], $c->add(1)->values()->all());
        self::assertSame(dict[0 => 1, 1 => 2], $c->add(2)->values()->all());
        self::assertSame(
            dict[0 => 1, 1 => 2, 2 => ''],
            $c->add('')->values()->all(),
        );
        self::assertSame(
            dict[0 => 1, 1 => 2, 2 => '', 3 => null],
            $c->add(null)->values()->all(),
        );
        self::assertSame(
            dict[0 => 1, 1 => 2, 2 => '', 3 => null, 4 => false],
            $c->add(false)->values()->all(),
        );
        self::assertSame(
            dict[0 => 1, 1 => 2, 2 => '', 3 => null, 4 => false, 5 => vec[]],
            $c->add(vec[])->values()->all(),
        );
        self::assertSame(
            dict[
                0 => 1,
                1 => 2,
                2 => '',
                3 => null,
                4 => false,
                5 => vec[],
                6 => 'name',
            ],
            $c->add('name')->values()->all(),
        );
    }

    public function testContainsOneItem(): void {
        self::assertFalse((new Collection(vec[]))->containsOneItem());
        self::assertTrue((new Collection(vec[1]))->containsOneItem());
        self::assertFalse((new Collection(vec[1, 2]))->containsOneItem());

        self::assertFalse(
            Collection::make(vec[1, 2, 2])
                ->containsOneItem(($number, $_) ==> $number === 2),
        );
        self::assertTrue(
            Collection::make(vec['ant', 'bear', 'cat'])
                ->containsOneItem(($word, $_) ==> Str\length($word) === 4),
        );
        self::assertFalse(
            Collection::make(vec['ant', 'bear', 'cat'])
                ->containsOneItem(($word, $_) ==> Str\length($word) > 4),
        );
    }

    public function testContainsManyItems(): void {
        self::assertFalse((new Collection(vec[]))->containsManyItems());
        self::assertFalse((new Collection(vec[1]))->containsManyItems());
        self::assertTrue((new Collection(vec[1, 2]))->containsManyItems());
        self::assertTrue((new Collection(vec[1, 2, 3]))->containsManyItems());

        self::assertTrue(
            Collection::make(vec[1, 2, 2])
                ->containsManyItems(($number, $_) ==> $number === 2),
        );
        self::assertFalse(
            Collection::make(vec['ant', 'bear', 'cat'])
                ->containsManyItems(($word, $_) ==> Str\length($word) === 4),
        );
        self::assertFalse(
            Collection::make(vec['ant', 'bear', 'cat'])
                ->containsManyItems(($word, $_) ==> Str\length($word) > 4),
        );
        self::assertTrue(
            Collection::make(vec['ant', 'bear', 'cat'])
                ->containsManyItems(($word, $_) ==> Str\length($word) === 3),
        );
    }

    public function testIterable(): void {
        $c = new Collection(vec['foo']);
        self::assertInstanceOf(\HH\KeyedIterator::class, $c->getIterator());
        self::assertSame(vec['foo'], vec($c));
    }

    public function testFilter(): void {
        $c = new Collection(vec[
            dict['id' => 1, 'name' => 'Hello'],
            dict['id' => 2, 'name' => 'World'],
        ]);
        self::assertSame(
            dict[1 => dict['id' => 2, 'name' => 'World']],
            $c->filter(($item, $_) ==> $item['id'] === 2)->all(),
        );

        $c = new Collection(vec['', 'Hello', '', 'World']);
        self::assertSame(
            dict[0 => 'Hello', 1 => 'World'],
            $c->filter()->values()->toArray(),
        );

        $c = new Collection(
            dict['id' => 1, 'first' => 'Hello', 'second' => 'World'],
        );
        self::assertSame(
            dict['first' => 'Hello', 'second' => 'World'],
            $c->filter(($_, $key) ==> $key !== 'id')->all(),
        );

        $c = new Collection(vec<mixed>[1, 2, 3, null, false, '', 0, vec[]]);
        self::assertSame(dict[0 => 1, 1 => 2, 2 => 3], $c->filter()->all());
    }

    public function testWhere(): void {
        $c = new Collection(vec<dict<string, arraykey>>[
            dict['v' => 1],
            dict['v' => 2],
            dict['v' => 3],
            dict['v' => '3'],
            dict['v' => 4],
        ]);
        $v = (dict<string, mixed> $x) ==> idx($x, 'v');

        self::assertSame(
            dict[0 => dict['v' => 3], 1 => dict['v' => '3']],
            $c->where($v, 3)->values()->all(),
        );
        self::assertSame(
            dict[0 => dict['v' => 3], 1 => dict['v' => '3']],
            $c->where($v, 3, '=')->values()->all(),
        );
        self::assertSame(
            dict[0 => dict['v' => 3], 1 => dict['v' => '3']],
            $c->where($v, 3, '==')->values()->all(),
        );
        self::assertSame(
            dict[0 => dict['v' => 3], 1 => dict['v' => '3']],
            $c->where($v, 3, 'garbage')->values()->all(),
        );
        self::assertSame(
            dict[0 => dict['v' => 3]],
            $c->where($v, 3, '===')->values()->all(),
        );

        self::assertSame(
            dict[0 => dict['v' => 1], 1 => dict['v' => 2], 2 => dict['v' => 4]],
            $c->where($v, 3, '<>')->values()->all(),
        );
        self::assertSame(
            dict[0 => dict['v' => 1], 1 => dict['v' => 2], 2 => dict['v' => 4]],
            $c->where($v, 3, '!=')->values()->all(),
        );
        self::assertSame(
            dict[
                0 => dict['v' => 1],
                1 => dict['v' => 2],
                2 => dict['v' => '3'],
                3 => dict['v' => 4],
            ],
            $c->where($v, 3, '!==')->values()->all(),
        );
        self::assertSame(
            dict[
                0 => dict['v' => 1],
                1 => dict['v' => 2],
                2 => dict['v' => 3],
                3 => dict['v' => '3'],
            ],
            $c->where($v, 3, '<=')->values()->all(),
        );
        self::assertSame(
            dict[
                0 => dict['v' => 3],
                1 => dict['v' => '3'],
                2 => dict['v' => 4],
            ],
            $c->where($v, 3, '>=')->values()->all(),
        );
        self::assertSame(
            dict[0 => dict['v' => 1], 1 => dict['v' => 2]],
            $c->where($v, 3, '<')->values()->all(),
        );
        self::assertSame(
            dict[0 => dict['v' => 4]],
            $c->where($v, 3, '>')->values()->all(),
        );

        $object = new CollectionTestTextItem('bar');

        self::assertSame(dict[], $c->where($v, $object)->values()->all());

        self::assertSame(
            $c->values()->all(),
            $c->where($v, $object, '<>')->values()->all(),
        );

        self::assertSame(
            $c->values()->all(),
            $c->where($v, $object, '!=')->values()->all(),
        );

        self::assertSame(
            $c->values()->all(),
            $c->where($v, $object, '!==')->values()->all(),
        );

        self::assertSame(dict[], $c->where($v, $object, '>')->values()->all());

        self::assertSame(
            dict[0 => dict['v' => 3], 1 => dict['v' => '3']],
            $c->where($value ==> $value['v'] === 3 || $value['v'] === '3')
                ->values()
                ->all(),
        );

        self::assertSame(
            dict[0 => dict['v' => 3]],
            $c->where($value ==> $value['v'] === 3)->values()->all(),
        );

        $c = new Collection(vec<dict<string, mixed>>[
            dict['v' => 1],
            dict['v' => $object],
        ]);
        self::assertSame(
            dict[0 => dict['v' => $object]],
            $c->where($v, $object)->values()->all(),
        );

        self::assertSame(
            dict[0 => dict['v' => 1], 1 => dict['v' => $object]],
            $c->where($v, null, '<>')->values()->all(),
        );

        self::assertSame(dict[], $c->where($v, null, '<')->values()->all());

        $html = new HtmlString('hello');
        $c = new Collection(vec<dict<string, mixed>>[
            dict['v' => 1],
            dict['v' => $html],
        ]);
        self::assertSame(
            dict[0 => dict['v' => $html]],
            $c->where($v, 'hello')->values()->all(),
        );

        $c = new Collection(vec<dict<string, mixed>>[
            dict['v' => 1],
            dict['v' => 'hello'],
        ]);
        self::assertSame(
            dict[0 => dict['v' => 'hello']],
            $c->where($v, new HtmlString('hello'))->values()->all(),
        );

        $c = new Collection(vec<dict<string, ?int>>[
            dict['v' => 1],
            dict['v' => 2],
            dict['v' => null],
        ]);
        self::assertSame(
            dict[0 => dict['v' => 1], 1 => dict['v' => 2]],
            $c->where($v)->values()->all(),
        );

        $c = new Collection(vec<dict<string, ?int>>[
            dict['v' => 1, 'g' => 3],
            dict['v' => 2, 'g' => 2],
            dict['v' => 2, 'g' => 3],
            dict['v' => 2, 'g' => null],
        ]);
        $g = (dict<string, mixed> $x) ==> idx($x, 'g');
        self::assertSame(
            dict[0 => dict['v' => 2, 'g' => 3]],
            $c->where($v, 2)->where($g, 3)->values()->all(),
        );
        self::assertSame(
            dict[0 => dict['v' => 2, 'g' => 3]],
            $c->where($v, 2)->where($g, 2, '>')->values()->all(),
        );
        self::assertSame(
            dict[],
            $c->where($v, 2)->where($g, 4)->values()->all(),
        );
        self::assertSame(
            dict[0 => dict['v' => 2, 'g' => null]],
            $c->where($v, 2)->whereNull($g)->values()->all(),
        );
    }

    public function testWhereStrict(): void {
        $c = new Collection(vec<dict<string, arraykey>>[
            dict['v' => 3],
            dict['v' => '3'],
        ]);

        self::assertSame(
            dict[0 => dict['v' => 3]],
            $c->whereStrict($x ==> $x['v'], 3)->values()->all(),
        );
    }

    public function testWhereInstanceOf(): void {
        $c = new Collection(vec<mixed>[
            new \stdClass(),
            new \stdClass(),
            new Collection(),
            new \stdClass(),
            new HtmlString(''),
        ]);
        self::assertCount(3, $c->whereInstanceOf(nameof \stdClass));
    }

    public function testWhereIn(): void {
        $c = new Collection(vec<dict<string, arraykey>>[
            dict['v' => 1],
            dict['v' => 2],
            dict['v' => 3],
            dict['v' => '3'],
            dict['v' => 4],
        ]);
        $v = (dict<string, arraykey> $x) ==> idx($x, 'v');
        self::assertSame(
            dict[
                0 => dict['v' => 1],
                1 => dict['v' => 3],
                2 => dict['v' => '3'],
            ],
            $c->whereIn($v, vec[1, 3])->values()->all(),
        );
        self::assertSame(
            dict[],
            $c->whereIn($v, vec[2])->whereIn($v, vec[1, 3])->values()->all(),
        );
        self::assertSame(
            dict[0 => dict['v' => 1]],
            $c->whereIn($v, vec[1])->whereIn($v, vec[1, 3])->values()->all(),
        );
    }

    public function testWhereInStrict(): void {
        $c = new Collection(vec<dict<string, arraykey>>[
            dict['v' => 1],
            dict['v' => 2],
            dict['v' => 3],
            dict['v' => '3'],
            dict['v' => 4],
        ]);
        self::assertSame(
            dict[0 => dict['v' => 1], 1 => dict['v' => 3]],
            $c->whereInStrict($x ==> $x['v'], vec[1, 3])->values()->all(),
        );
    }

    public function testWhereNotIn(): void {
        $c = new Collection(vec<dict<string, arraykey>>[
            dict['v' => 1],
            dict['v' => 2],
            dict['v' => 3],
            dict['v' => '3'],
            dict['v' => 4],
        ]);
        $v = (dict<string, arraykey> $x) ==> idx($x, 'v');
        self::assertSame(
            dict[0 => dict['v' => 2], 1 => dict['v' => 4]],
            $c->whereNotIn($v, vec[1, 3])->values()->all(),
        );
        self::assertSame(
            dict[0 => dict['v' => 4]],
            $c->whereNotIn($v, vec[2])
                ->whereNotIn($v, vec[1, 3])
                ->values()
                ->all(),
        );
    }

    public function testWhereNotInStrict(): void {
        $c = new Collection(vec<dict<string, arraykey>>[
            dict['v' => 1],
            dict['v' => 2],
            dict['v' => 3],
            dict['v' => '3'],
            dict['v' => 4],
        ]);
        self::assertSame(
            dict[
                0 => dict['v' => 2],
                1 => dict['v' => '3'],
                2 => dict['v' => 4],
            ],
            $c->whereNotInStrict($x ==> $x['v'], vec[1, 3])->values()->all(),
        );
    }

    public function testValues(): void {
        $c = new Collection(vec[
            dict['id' => 1, 'name' => 'Hello'],
            dict['id' => 2, 'name' => 'World'],
        ]);
        self::assertSame(
            dict[0 => dict['id' => 2, 'name' => 'World']],
            $c->filter(($item, $_) ==> $item['id'] === 2)->values()->all(),
        );
    }

    public function testValuesResetKey(): void {
        $data = new Collection(dict[1 => 'a', 2 => 'b', 3 => 'c']);
        self::assertSame(
            dict[0 => 'a', 1 => 'b', 2 => 'c'],
            $data->values()->all(),
        );
    }

    public function testValue(): void {
        $c = new Collection(vec[
            dict['id' => 1, 'name' => 'Hello'],
            dict['id' => 2, 'name' => 'World'],
        ]);

        self::assertSame('Hello', $c->value($x ==> $x['name']));
        self::assertSame(
            'World',
            $c->where($x ==> $x['id'], 2)->value($x ==> $x['name']),
        );

        $c = new Collection(
            vec<shape('id' => int, 'pivot' => dict<string, string>)>[
                shape('id' => 1, 'pivot' => dict['value' => 'foo']),
                shape('id' => 2, 'pivot' => dict['value' => 'bar']),
            ],
        );

        self::assertSame(dict['value' => 'foo'], $c->value($x ==> $x['pivot']));
        self::assertSame('foo', $c->value($x ==> $x['pivot']['value']));
        self::assertSame(
            'bar',
            $c->where($x ==> $x['id'], 2)->value($x ==> $x['pivot']['value']),
        );
    }

    public function testValueUsingEnum(): void {
        $c = new Collection(vec[
            dict['id' => 1, 'name' => StaffEnum::Taylor],
            dict['id' => 2, 'name' => StaffEnum::Joe],
        ]);

        self::assertSame(StaffEnum::Taylor, $c->value($x ==> $x['name']));
        self::assertSame(
            StaffEnum::Joe,
            $c->where($x ==> $x['id'], 2)->value($x ==> $x['name']),
        );
    }

    public function testValueWithNegativeValue(): void {
        $c = new Collection(vec[
            dict['id' => 1, 'balance' => 0],
            dict['id' => 2, 'balance' => 200],
        ]);

        self::assertSame(0, $c->value($x ==> $x['balance']));

        $c = new Collection(vec<dict<string, arraykey>>[
            dict['id' => 1, 'balance' => ''],
            dict['id' => 2, 'balance' => 200],
        ]);

        self::assertSame('', $c->value($x ==> $x['balance']));

        $c = new Collection(vec<dict<string, ?int>>[
            dict['id' => 1, 'balance' => null],
            dict['id' => 2, 'balance' => 200],
        ]);

        self::assertNull($c->value($x ==> $x['balance']));
    }

    public function testBetween(): void {
        $c = new Collection(vec<dict<string, arraykey>>[
            dict['v' => 1],
            dict['v' => 2],
            dict['v' => 3],
            dict['v' => '3'],
            dict['v' => 4],
        ]);
        $v = (dict<string, arraykey> $x) ==> idx($x, 'v');

        self::assertSame(
            dict[
                0 => dict['v' => 2],
                1 => dict['v' => 3],
                2 => dict['v' => '3'],
                3 => dict['v' => 4],
            ],
            $c->whereBetween($v, vec[2, 4])->values()->all(),
        );
        self::assertSame(
            dict[0 => dict['v' => 1]],
            $c->whereBetween($v, vec[-1, 1])->all(),
        );
        self::assertSame(
            dict[0 => dict['v' => 3], 1 => dict['v' => '3']],
            $c->whereBetween($v, vec[3, 3])->values()->all(),
        );
    }

    public function testWhereNotBetween(): void {
        $c = new Collection(vec<dict<string, arraykey>>[
            dict['v' => 1],
            dict['v' => 2],
            dict['v' => 3],
            dict['v' => '3'],
            dict['v' => 4],
        ]);
        $v = (dict<string, arraykey> $x) ==> idx($x, 'v');

        self::assertSame(
            dict[0 => dict['v' => 1]],
            $c->whereNotBetween($v, vec[2, 4])->values()->all(),
        );
        self::assertSame(
            dict[
                0 => dict['v' => 2],
                1 => dict['v' => 3],
                2 => dict['v' => '3'],
                3 => dict['v' => 4],
            ],
            $c->whereNotBetween($v, vec[-1, 1])->values()->all(),
        );
        self::assertSame(
            dict[0 => dict['v' => 1], 1 => dict['v' => 2], 2 => dict['v' => 4]],
            $c->whereNotBetween($v, vec[3, 3])->values()->all(),
        );
        self::assertSame(
            dict[0 => dict['v' => 1], 1 => dict['v' => 4]],
            $c->whereNotBetween($v, vec[2, 3])->values()->all(),
        );
    }

    public function testFlatten(): void {
        $expected = dict[0 => '#foo', 1 => '#bar', 2 => '#baz'];

        // Flat arrays are unaffected
        $c = new Collection(vec['#foo', '#bar', '#baz']);
        self::assertSame($expected, $c->flatten()->all());

        // Nested arrays are flattened with existing flat items
        $c = new Collection(vec<mixed>[vec['#foo', '#bar'], '#baz']);
        self::assertSame($expected, $c->flatten()->all());

        // Sets of nested arrays are flattened
        $c = new Collection(vec[vec['#foo', '#bar'], vec['#baz']]);
        self::assertSame($expected, $c->flatten()->all());

        // Deeply nested arrays are flattened
        $c = new Collection(
            vec<mixed>[vec<mixed>['#foo', vec['#bar']], vec['#baz']],
        );
        self::assertSame($expected, $c->flatten()->all());

        // Nested collections are flattened alongside arrays
        $c = new Collection(
            vec<mixed>[new Collection(vec['#foo', '#bar']), vec['#baz']],
        );
        self::assertSame($expected, $c->flatten()->all());

        // Nested collections containing plain arrays are flattened
        $c = new Collection(vec<mixed>[
            new Collection(vec<mixed>['#foo', vec['#bar']]),
            vec['#baz'],
        ]);
        self::assertSame($expected, $c->flatten()->all());

        // Nested arrays containing collections are flattened
        $c = new Collection(vec<mixed>[
            vec<mixed>['#foo', new Collection(vec['#bar'])],
            vec['#baz'],
        ]);
        self::assertSame($expected, $c->flatten()->all());

        // Nested arrays containing collections containing arrays are flattened
        $c = new Collection(vec<mixed>[
            vec<mixed>[
                '#foo',
                new Collection(vec<mixed>['#bar', vec['#zap']]),
            ],
            vec['#baz'],
        ]);
        self::assertSame(
            dict[0 => '#foo', 1 => '#bar', 2 => '#zap', 3 => '#baz'],
            $c->flatten()->all(),
        );
    }

    public function testFlattenWithDepth(): void {
        // No depth flattens recursively
        $c = new Collection(
            vec<mixed>[
                vec<mixed>['#foo', vec<mixed>['#bar', vec['#baz']]],
                '#zap',
            ],
        );
        self::assertSame(
            dict[0 => '#foo', 1 => '#bar', 2 => '#baz', 3 => '#zap'],
            $c->flatten()->all(),
        );

        // Specifying a depth only flattens to that depth
        self::assertSame(
            dict[
                0 => '#foo',
                1 => vec<mixed>['#bar', vec['#baz']],
                2 => '#zap',
            ],
            $c->flatten(1)->all(),
        );

        self::assertSame(
            dict[0 => '#foo', 1 => '#bar', 2 => vec['#baz'], 3 => '#zap'],
            $c->flatten(2)->all(),
        );
    }

    public function testFlattenIgnoresKeys(): void {
        // No depth ignores keys
        $c = new Collection(dict<arraykey, mixed>[
            0 => '#foo',
            1 => dict['key' => '#bar'],
            2 => dict['key' => '#baz'],
            'key' => '#zap',
        ]);
        self::assertSame(
            dict[0 => '#foo', 1 => '#bar', 2 => '#baz', 3 => '#zap'],
            $c->flatten()->all(),
        );

        // Depth of 1 ignores keys
        self::assertSame(
            dict[0 => '#foo', 1 => '#bar', 2 => '#baz', 3 => '#zap'],
            $c->flatten(1)->all(),
        );
    }

    public function testMergeArray(): void {
        $c = new Collection(dict<string, arraykey>['name' => 'Hello']);
        self::assertSame(
            dict['name' => 'Hello', 'id' => 1],
            $c->merge(dict['id' => 1])->all(),
        );
    }

    public function testMergeCollection(): void {
        $c = new Collection(dict<string, arraykey>['name' => 'Hello']);
        self::assertSame(
            dict['name' => 'World', 'id' => 1],
            $c->merge(
                (new Collection(dict['name' => 'World', 'id' => 1]))->all(),
            )
                ->all(),
        );
    }

    public function testMergeRecursiveArray(): void {
        $c = new Collection(
            dict<string, arraykey>['name' => 'Hello', 'id' => 1],
        );
        self::assertSame(
            dict['name' => 'Hello', 'id' => dict[0 => 1, 1 => 2]],
            $c->mergeRecursive(dict['id' => 2])->all(),
        );
    }

    public function testMergeRecursiveCollection(): void {
        $c = new Collection(dict<string, mixed>[
            'name' => 'Hello',
            'id' => 1,
            'meta' => dict['tags' => vec['a', 'b'], 'roles' => 'admin'],
        ]);
        self::assertSame(
            dict[
                'name' => 'Hello',
                'id' => 1,
                'meta' => dict[
                    'tags' => dict[0 => 'a', 1 => 'b', 2 => 'c'],
                    'roles' => dict[0 => 'admin', 1 => 'editor'],
                ],
            ],
            $c->mergeRecursive(
                (
                    new Collection(dict<string, mixed>[
                        'meta' => dict<string, mixed>[
                            'tags' => vec['c'],
                            'roles' => 'editor',
                        ],
                    ])
                )->all(),
            )
                ->all(),
        );
    }

    public function testMultiplyCollection(): void {
        $item = dict<arraykey, mixed>['tags' => vec['a', 'b'], 0 => 'admin'];
        $c = new Collection(vec<mixed>['Hello', 1, $item]);

        self::assertSame(dict[], $c->multiply(-1)->all());
        self::assertSame(dict[], $c->multiply(0)->all());

        self::assertSame(
            dict[0 => 'Hello', 1 => 1, 2 => $item],
            $c->multiply(1)->all(),
        );

        self::assertSame(
            dict(vec<mixed>[
                'Hello',
                1,
                $item,
                'Hello',
                1,
                $item,
                'Hello',
                1,
                $item,
            ]),
            $c->multiply(3)->all(),
        );
    }

    public function testReplaceArray(): void {
        $c = new Collection(vec['a', 'b', 'c']);
        self::assertSame(
            dict[0 => 'a', 1 => 'd', 2 => 'e'],
            $c->replace(dict[1 => 'd', 2 => 'e'])->all(),
        );

        $c = new Collection(vec['a', 'b', 'c']);
        self::assertSame(
            dict[0 => 'a', 1 => 'd', 2 => 'e', 3 => 'f', 4 => 'g'],
            $c->replace(dict[1 => 'd', 2 => 'e', 3 => 'f', 4 => 'g'])->all(),
        );

        $c = new Collection(
            dict<string, arraykey>['name' => 'amir', 'family' => 'otwell'],
        );
        self::assertSame(
            dict['name' => 'taylor', 'family' => 'otwell', 'age' => 26],
            $c->replace(dict['name' => 'taylor', 'age' => 26])->all(),
        );
    }

    public function testReplaceCollection(): void {
        $c = new Collection(vec['a', 'b', 'c']);
        self::assertSame(
            dict[0 => 'a', 1 => 'd', 2 => 'e'],
            $c->replace((new Collection(dict[1 => 'd', 2 => 'e']))->all())
                ->all(),
        );

        $c = new Collection(
            dict<string, arraykey>['name' => 'amir', 'family' => 'otwell'],
        );
        self::assertSame(
            dict['name' => 'taylor', 'family' => 'otwell', 'age' => 26],
            $c->replace(
                (
                    new Collection(dict<string, arraykey>[
                        'name' => 'taylor',
                        'age' => 26,
                    ])
                )->all(),
            )
                ->all(),
        );
    }

    public function testReplaceRecursiveArray(): void {
        $c = new Collection(vec<mixed>['a', 'b', vec['c', 'd']]);
        self::assertSame(
            dict[0 => 'z', 1 => 'b', 2 => dict[0 => 'c', 1 => 'e']],
            $c->replaceRecursive(
                dict<int, mixed>[0 => 'z', 2 => dict[1 => 'e']],
            )
                ->all(),
        );

        self::assertSame(
            dict[0 => 'z', 1 => 'b', 2 => dict[0 => 'c', 1 => 'e'], 3 => 'f'],
            $c->replaceRecursive(
                dict<int, mixed>[0 => 'z', 2 => dict[1 => 'e'], 3 => 'f'],
            )
                ->all(),
        );
    }

    public function testReplaceRecursiveCollection(): void {
        $c = new Collection(vec<mixed>['a', 'b', vec['c', 'd']]);
        self::assertSame(
            dict[0 => 'z', 1 => 'b', 2 => dict[0 => 'c', 1 => 'e']],
            $c->replaceRecursive(
                (
                    new Collection(
                        dict<int, mixed>[0 => 'z', 2 => dict[1 => 'e']],
                    )
                )
                    ->all(),
            )
                ->all(),
        );
    }

    public function testUnionArray(): void {
        $c = new Collection(dict<string, arraykey>['name' => 'Hello']);
        self::assertSame(
            dict['name' => 'Hello', 'id' => 1],
            $c->union(dict['id' => 1])->all(),
        );
    }

    public function testUnionCollection(): void {
        $c = new Collection(dict<string, arraykey>['name' => 'Hello']);
        self::assertSame(
            dict['name' => 'Hello', 'id' => 1],
            $c->union(
                (
                    new Collection(dict<string, arraykey>[
                        'name' => 'World',
                        'id' => 1,
                    ])
                )->all(),
            )
                ->all(),
        );
    }

    public function testDiffCollection(): void {
        $c = new Collection(
            dict<string, arraykey>['id' => 1, 'first_word' => 'Hello'],
        );
        self::assertSame(
            dict['id' => 1],
            $c->diff(new Collection(
                dict<string, arraykey>[
                    'first_word' => 'Hello',
                    'last_word' => 'World',
                ],
            ))
                ->all(),
        );
    }

    public function testDiffUsingWithCollection(): void {
        $c = new Collection(vec['en_GB', 'fr', 'HR']);
        // demonstrate that diff won't support case insensitivity
        self::assertSame(
            dict[0 => 'en_GB', 1 => 'fr', 2 => 'HR'],
            $c->diff(new Collection(vec['en_gb', 'hr']))->values()->toArray(),
        );
        // allow for case insensitive difference
        self::assertSame(
            dict[0 => 'fr'],
            $c->diffUsing(
                new Collection(vec['en_gb', 'hr']),
                ($a, $b) ==> Str\compare_ci($a, $b),
            )
                ->values()
                ->toArray(),
        );
    }

    public function testDiffKeys(): void {
        $c1 = new Collection(
            dict<string, arraykey>['id' => 1, 'first_word' => 'Hello'],
        );
        $c2 = new Collection(
            dict<string, arraykey>['id' => 123, 'foo_bar' => 'Hello'],
        );
        self::assertSame(
            dict['first_word' => 'Hello'],
            $c1->diffKeys($c2->all())->all(),
        );
    }

    public function testDiffKeysUsing(): void {
        $c1 = new Collection(
            dict<string, arraykey>['id' => 1, 'first_word' => 'Hello'],
        );
        $c2 = new Collection(
            dict<string, arraykey>['ID' => 123, 'foo_bar' => 'Hello'],
        );
        // demonstrate that diffKeys won't support case insensitivity
        self::assertSame(
            dict['id' => 1, 'first_word' => 'Hello'],
            $c1->diffKeys($c2->all())->all(),
        );
        // allow for case insensitive difference
        self::assertSame(
            dict['first_word' => 'Hello'],
            $c1->diffKeysUsing($c2->all(), ($a, $b) ==> Str\compare_ci($a, $b))
                ->all(),
        );
    }

    public function testDiffAssoc(): void {
        $c1 = new Collection(dict<string, arraykey>[
            'id' => 1,
            'first_word' => 'Hello',
            'not_affected' => 'value',
        ]);
        $c2 = new Collection(dict<string, arraykey>[
            'id' => 123,
            'foo_bar' => 'Hello',
            'not_affected' => 'value',
        ]);
        self::assertSame(
            dict['id' => 1, 'first_word' => 'Hello'],
            $c1->diffAssoc($c2->all())->all(),
        );
    }

    public function testDiffAssocUsing(): void {
        $c1 = new Collection(
            dict<arraykey, string>[
                'a' => 'green',
                'b' => 'brown',
                'c' => 'blue',
                0 => 'red',
            ],
        );
        $c2 = new Collection(
            dict<arraykey, string>['A' => 'green', 0 => 'yellow', 1 => 'red'],
        );
        // demonstrate that the case of the keys will affect the output when diffAssoc is used
        self::assertSame(
            dict['a' => 'green', 'b' => 'brown', 'c' => 'blue', 0 => 'red'],
            $c1->diffAssoc($c2->all())->all(),
        );
        // allow for case insensitive difference
        self::assertSame(
            dict['b' => 'brown', 'c' => 'blue', 0 => 'red'],
            $c1->diffAssocUsing(
                $c2->all(),
                ($a, $b) ==> Str\compare_ci((string)$a, (string)$b),
            )
                ->all(),
        );
    }

    public function testDuplicatesWithKey(): void {
        $items = vec[
            dict['framework' => 'vue'],
            dict['framework' => 'laravel'],
            dict['framework' => 'laravel'],
        ];
        $duplicates = Collection::make($items)
            ->duplicates($item ==> $item['framework'])
            ->all();
        self::assertSame(dict[2 => 'laravel'], $duplicates);

        // works with key and strict
        $items = vec[
            dict['Framework' => 'vue'],
            dict['framework' => 'vue'],
            dict['Framework' => 'vue'],
        ];
        $duplicates = Collection::make($items)
            ->duplicates($item ==> $item['Framework'] ?? null, true)
            ->all();
        self::assertSame(dict[2 => 'vue'], $duplicates);
    }

    public function testDuplicatesWithCallback(): void {
        $items = vec[
            dict['framework' => 'vue'],
            dict['framework' => 'laravel'],
            dict['framework' => 'laravel'],
        ];
        $duplicates = Collection::make($items)
            ->duplicates($item ==> $item['framework'])
            ->all();
        self::assertSame(dict[2 => 'laravel'], $duplicates);
    }

    public function testFlattenWithMixedCollectionTypes(): void {
        $c = new Collection(vec[
            new Collection(vec['#foo', LazyCollection::make(vec['#bar'])]),
            LazyCollection::make(vec['#baz', new Collection(vec['#zap'])]),
        ]);
        self::assertSame(
            dict[0 => '#foo', 1 => '#bar', 2 => '#baz', 3 => '#zap'],
            $c->flatten()->all(),
        );
    }

    public function testCollapseWithKeysWithMixedCollectionTypes(): void {
        $data = new Collection(vec[
            new Collection(dict['a' => 1, 'b' => 2]),
            LazyCollection::make(dict['b' => 3, 'c' => 4]),
        ]);
        self::assertSame(
            dict['a' => 1, 'b' => 3, 'c' => 4],
            $data->collapseWithKeys()->all(),
        );
    }

    public function testFlipSkipsUnsupportedValues(): void {
        $data = new Collection(dict[
            'string' => 'taylor',
            'integer' => 1,
            'null' => null,
            'false' => false,
            'true' => true,
            'float' => 1.5,
            'array' => vec[],
            'object' => new \stdClass(),
        ]);

        self::assertSame(
            dict['taylor' => 'string', 1 => 'integer'],
            $data->flip()->all(),
        );
    }

    public function testDuplicates(): void {
        $duplicates = Collection::make(
            vec<mixed>[1, 2, 1, 'laravel', null, 'laravel', 'php', null],
        )
            ->duplicates()
            ->all();
        self::assertSame(dict[2 => 1, 5 => 'laravel', 7 => null], $duplicates);

        // does loose comparison
        $duplicates = Collection::make(vec<mixed>[2, '2', vec[], null])
            ->duplicates()
            ->all();
        self::assertSame(dict[1 => '2', 3 => null], $duplicates);

        // works with mix of primitives
        $duplicates = Collection::make(
            vec<mixed>[1, '2', vec['laravel'], vec['laravel'], null, '2'],
        )
            ->duplicates()
            ->all();
        self::assertSame(dict[3 => vec['laravel'], 5 => '2'], $duplicates);
    }

    public function testDuplicatesWithStrict(): void {
        $duplicates = Collection::make(
            vec<mixed>[1, 2, 1, 'laravel', null, 'laravel', 'php', null],
        )
            ->duplicatesStrict()
            ->all();
        self::assertSame(dict[2 => 1, 5 => 'laravel', 7 => null], $duplicates);

        // does strict comparison
        $duplicates = Collection::make(vec<mixed>[2, '2', vec[], null])
            ->duplicatesStrict()
            ->all();
        self::assertSame(dict[], $duplicates);

        // works with mix of primitives
        $duplicates = Collection::make(
            vec<mixed>[1, '2', vec['laravel'], vec['laravel'], null, '2'],
        )
            ->duplicatesStrict()
            ->all();
        self::assertSame(dict[3 => vec['laravel'], 5 => '2'], $duplicates);

        // works with mix of primitives, objects, and numbers
        $expected = new Collection(vec['laravel']);
        $duplicates = Collection::make(vec<mixed>[
            new Collection(vec['laravel']),
            $expected,
            $expected,
            vec[],
            '2',
            '2',
        ])
            ->duplicatesStrict()
            ->all();
        self::assertSame(dict[2 => $expected, 5 => '2'], $duplicates);
    }

    public function testEach(): void {
        $original = dict<arraykey, arraykey>[
            0 => 1,
            1 => 2,
            'foo' => 'bar',
            'bam' => 'baz',
        ];
        $c = new Collection($original);

        $result = new Ref(dict[]);
        $c->each(($item, $key) ==> {
            $result->value[$key] = $item;
        });
        self::assertSame($original, $result->value);

        $result->value = dict[];
        $c->each(($item, $key) ==> {
            $result->value[$key] = $item;
            if ($key is string) {
                return false;
            }
            return null;
        });
        self::assertSame(dict[0 => 1, 1 => 2, 'foo' => 'bar'], $result->value);
    }

    public function testEachSpread(): void {
        $c = new Collection(vec[vec<arraykey>[1, 'a'], vec<arraykey>[2, 'b']]);

        $result = new Ref(vec[]);
        $c->eachSpread((mixed ...$args) ==> {
            $result->value[] = vec[$args[0], $args[1]];
        });
        self::assertSame(vec($c->all()), $result->value);

        $result->value = vec[];
        $c->eachSpread((mixed ...$args) ==> {
            $result->value[] = vec[$args[0], $args[1]];

            return false;
        });
        self::assertSame(vec[vec[1, 'a']], $result->value);

        $result->value = vec[];
        $c->eachSpread((mixed ...$args) ==> {
            $result->value[] = vec[$args[0], $args[1], $args[2]];
        });
        self::assertSame(vec[vec[1, 'a', 0], vec[2, 'b', 1]], $result->value);

        $c = new Collection(vec[
            new Collection(vec<arraykey>[1, 'a']),
            new Collection(vec<arraykey>[2, 'b']),
        ]);
        $result->value = vec[];
        $c->eachSpread((mixed ...$args) ==> {
            $result->value[] = vec[$args[0], $args[1], $args[2]];
        });
        self::assertSame(vec[vec[1, 'a', 0], vec[2, 'b', 1]], $result->value);
    }

    public function testIntersectCollection(): void {
        $c = new Collection(
            dict<string, arraykey>['id' => 1, 'first_word' => 'Hello'],
        );
        self::assertSame(
            dict['first_word' => 'Hello'],
            $c->intersect(new Collection(
                dict<string, arraykey>[
                    'first_world' => 'Hello',
                    'last_word' => 'World',
                ],
            ))
                ->all(),
        );
    }

    public function testIntersectUsingCollection(): void {
        $collect = new Collection(vec['green', 'brown', 'blue']);

        self::assertSame(
            dict[0 => 'green', 1 => 'brown'],
            $collect->intersectUsing(
                new Collection(vec['GREEN', 'brown', 'yellow']),
                ($a, $b) ==> Str\compare_ci($a, $b),
            )
                ->all(),
        );
    }

    public function testIntersectAssocCollection(): void {
        $array1 = new Collection(
            dict<arraykey, string>[
                'a' => 'green',
                'b' => 'brown',
                'c' => 'blue',
                0 => 'red',
            ],
        );
        $array2 = new Collection(
            dict<arraykey, string>[
                'a' => 'green',
                'b' => 'yellow',
                0 => 'blue',
                1 => 'red',
            ],
        );

        self::assertSame(
            dict['a' => 'green'],
            $array1->intersectAssoc($array2->all())->all(),
        );
    }

    public function testIntersectAssocUsingCollection(): void {
        $array1 = new Collection(
            dict<arraykey, string>[
                'a' => 'green',
                'b' => 'brown',
                'c' => 'blue',
                0 => 'red',
            ],
        );
        $array2 = new Collection(
            dict<arraykey, string>[
                'a' => 'GREEN',
                'B' => 'brown',
                0 => 'yellow',
                1 => 'red',
            ],
        );

        self::assertSame(
            dict['b' => 'brown'],
            $array1->intersectAssocUsing(
                $array2->all(),
                ($a, $b) ==> Str\compare_ci((string)$a, (string)$b),
            )
                ->all(),
        );
    }

    public function testIntersectByKeys(): void {
        $c = new Collection(
            dict<string, arraykey>['name' => 'Mateus', 'age' => 18],
        );
        self::assertSame(
            dict['name' => 'Mateus'],
            $c->intersectByKeys(
                dict['name' => 'Mateus', 'surname' => 'Guimaraes'],
            )
                ->all(),
        );

        $c = new Collection(
            dict<string, arraykey>[
                'name' => 'taylor',
                'family' => 'otwell',
                'age' => 26,
            ],
        );
        self::assertSame(
            dict['name' => 'taylor', 'family' => 'otwell'],
            $c->intersectByKeys(
                dict<string, arraykey>[
                    'height' => 180,
                    'name' => 'amir',
                    'family' => 'moharami',
                ],
            )
                ->all(),
        );
    }

    public function testUnique(): void {
        $c = new Collection(vec['Hello', 'World', 'World']);
        self::assertSame(dict[0 => 'Hello', 1 => 'World'], $c->unique()->all());

        $c = new Collection(
            vec[vec[1, 2], vec[1, 2], vec[2, 3], vec[3, 4], vec[2, 3]],
        );
        self::assertSame(
            dict[0 => vec[1, 2], 1 => vec[2, 3], 2 => vec[3, 4]],
            $c->unique()->values()->all(),
        );
    }

    public function testUniqueWithCallback(): void {
        $c = new Collection(dict[
            1 => dict['id' => 1, 'first' => 'Taylor', 'last' => 'Otwell'],
            2 => dict['id' => 2, 'first' => 'Taylor', 'last' => 'Otwell'],
            3 => dict['id' => 3, 'first' => 'Abigail', 'last' => 'Otwell'],
            4 => dict['id' => 4, 'first' => 'Abigail', 'last' => 'Otwell'],
            5 => dict['id' => 5, 'first' => 'Taylor', 'last' => 'Swift'],
            6 => dict['id' => 6, 'first' => 'Taylor', 'last' => 'Swift'],
        ]);

        self::assertSame(
            dict[
                1 => dict['id' => 1, 'first' => 'Taylor', 'last' => 'Otwell'],
                3 => dict['id' => 3, 'first' => 'Abigail', 'last' => 'Otwell'],
            ],
            $c->unique(($item, $_) ==> $item['first'])->all(),
        );

        self::assertSame(
            dict[
                1 => dict['id' => 1, 'first' => 'Taylor', 'last' => 'Otwell'],
                3 => dict['id' => 3, 'first' => 'Abigail', 'last' => 'Otwell'],
                5 => dict['id' => 5, 'first' => 'Taylor', 'last' => 'Swift'],
            ],
            $c->unique(
                ($item, $_) ==> (string)$item['first'].(string)$item['last'],
            )
                ->all(),
        );

        self::assertSame(
            dict[
                1 => dict['id' => 1, 'first' => 'Taylor', 'last' => 'Otwell'],
                2 => dict['id' => 2, 'first' => 'Taylor', 'last' => 'Otwell'],
            ],
            $c->unique(($_, $key) ==> $key % 2)->all(),
        );
    }

    public function testUniqueStrict(): void {
        $c = new Collection(vec[
            dict['id' => '0', 'name' => 'zero'],
            dict['id' => '00', 'name' => 'double zero'],
            dict['id' => '0', 'name' => 'again zero'],
        ]);

        self::assertSame(
            dict[
                0 => dict['id' => '0', 'name' => 'zero'],
                1 => dict['id' => '00', 'name' => 'double zero'],
            ],
            $c->uniqueStrict(($x, $_) ==> $x['id'])->all(),
        );
    }

    public function testCollapse(): void {
        // Normal case: a two-dimensional array with different elements
        $object1 = new \stdClass();
        $object2 = new \stdClass();
        $data = new Collection(vec[vec[$object1], vec[$object2]]);
        self::assertSame(
            dict[0 => $object1, 1 => $object2],
            $data->collapse()->all(),
        );

        // Case including numeric and string elements
        $data = new Collection(vec<mixed>[
            vec[1],
            vec[2],
            vec[3],
            vec['foo', 'bar'],
            new Collection(vec['baz', 'boom']),
        ]);
        self::assertSame(
            dict(vec<arraykey>[1, 2, 3, 'foo', 'bar', 'baz', 'boom']),
            $data->collapse()->all(),
        );

        // Case with empty two-dimensional arrays
        $data = new Collection(vec[vec[], vec[], vec[]]);
        self::assertSame(dict[], $data->collapse()->all());

        // Case with both empty arrays and arrays with elements
        $data = new Collection(
            vec<vec<arraykey>>[vec[], vec[1, 2], vec[], vec['foo', 'bar']],
        );
        self::assertSame(
            dict(vec<arraykey>[1, 2, 'foo', 'bar']),
            $data->collapse()->all(),
        );
    }

    public function testCollapseWithNestedCollections(): void {
        $data = new Collection(vec[
            new Collection(vec[1, 2, 3]),
            new Collection(vec[4, 5, 6]),
        ]);
        self::assertSame(dict(vec[1, 2, 3, 4, 5, 6]), $data->collapse()->all());
    }

    public function testCollapseWithMixedCollectionTypes(): void {
        $data = new Collection(vec<mixed>[
            new Collection(vec[1, 2]),
            LazyCollection::make(vec[3, 4]),
            vec[5],
        ]);
        self::assertSame(dict(vec[1, 2, 3, 4, 5]), $data->collapse()->all());
    }

    public function testCollapseWithKeys(): void {
        $data = new Collection(
            vec<mixed>[dict[1 => 'a'], dict[3 => 'c'], dict[2 => 'b'], 'drop'],
        );
        self::assertSame(
            dict[1 => 'a', 3 => 'c', 2 => 'b'],
            $data->collapseWithKeys()->all(),
        );

        // Case with an already flat collection
        $data = new Collection(vec['a', 'b', 'c']);
        self::assertSame(dict[], $data->collapseWithKeys()->all());
    }

    public function testCollapseWithKeysOnNestedCollections(): void {
        $data = new Collection(vec<mixed>[
            new Collection(dict['a' => '1a', 'b' => '1b']),
            new Collection(dict['b' => '2b', 'c' => '2c']),
            'drop',
        ]);
        self::assertSame(
            dict['a' => '1a', 'b' => '2b', 'c' => '2c'],
            $data->collapseWithKeys()->all(),
        );
    }

    public function testCollapseWithKeysWithStringKeys(): void {
        $data = new Collection(
            dict[
                'first' => dict['a' => 1, 'b' => 2],
                'second' => dict['c' => 3],
            ],
        );
        self::assertSame(
            dict['a' => 1, 'b' => 2, 'c' => 3],
            $data->collapseWithKeys()->all(),
        );

        // Case with mixed integer and string keys
        $data = new Collection(dict<arraykey, mixed>[
            5 => dict['a' => 1],
            'second' => new Collection(dict['b' => 2, 'a' => 3]),
        ]);
        self::assertSame(
            dict['a' => 3, 'b' => 2],
            $data->collapseWithKeys()->all(),
        );
    }

    public function testJoin(): void {
        self::assertSame(
            'a, b, c',
            (new Collection(vec['a', 'b', 'c']))->join(', '),
        );

        self::assertSame(
            'a, b and c',
            (new Collection(vec['a', 'b', 'c']))->join(', ', ' and '),
        );

        self::assertSame(
            'a and b',
            (new Collection(vec['a', 'b']))->join(', ', ' and '),
        );

        self::assertSame('a', (new Collection(vec['a']))->join(', ', ' and '));

        self::assertSame('', (new Collection(vec[]))->join(', ', ' and '));
    }

    public function testCrossJoin(): void {
        // Cross join with an array
        self::assertSame(
            dict[
                0 => vec[1, 'a'],
                1 => vec[1, 'b'],
                2 => vec[2, 'a'],
                3 => vec[2, 'b'],
            ],
            (new Collection(vec<arraykey>[1, 2]))->crossJoin(vec['a', 'b'])
                ->all(),
        );

        // Cross join with a collection
        self::assertSame(
            dict[
                0 => vec[1, 'a'],
                1 => vec[1, 'b'],
                2 => vec[2, 'a'],
                3 => vec[2, 'b'],
            ],
            (new Collection(vec<arraykey>[1, 2]))
                ->crossJoin(new Collection(vec['a', 'b']))
                ->all(),
        );

        // Cross join with 2 collections
        self::assertSame(
            dict(vec[
                vec[1, 'a', 'I'],
                vec[1, 'a', 'II'],
                vec[1, 'b', 'I'],
                vec[1, 'b', 'II'],
                vec[2, 'a', 'I'],
                vec[2, 'a', 'II'],
                vec[2, 'b', 'I'],
                vec[2, 'b', 'II'],
            ]),
            (new Collection(vec<arraykey>[1, 2]))->crossJoin(
                new Collection(vec['a', 'b']),
                new Collection(vec['I', 'II']),
            )
                ->all(),
        );
    }

    public function testSort(): void {
        $data = (new Collection(vec[5, 3, 1, 2, 4]))->sort();
        self::assertSame(dict(vec[1, 2, 3, 4, 5]), $data->values()->all());

        $data = (new Collection(vec[-1, -3, -2, -4, -5, 0, 5, 3, 1, 2, 4]))
            ->sort();
        self::assertSame(
            dict(vec[-5, -4, -3, -2, -1, 0, 1, 2, 3, 4, 5]),
            $data->values()->all(),
        );

        $data = (new Collection(vec['foo', 'bar-10', 'bar-1']))->sort();
        self::assertSame(
            dict(vec['bar-1', 'bar-10', 'foo']),
            $data->values()->all(),
        );

        $data = (new Collection(vec['T2', 'T1', 'T10']))->sort();
        self::assertSame(dict(vec['T1', 'T10', 'T2']), $data->values()->all());
    }

    public function testSortDesc(): void {
        $data = (new Collection(vec[5, 3, 1, 2, 4]))->sortDesc();
        self::assertSame(dict(vec[5, 4, 3, 2, 1]), $data->values()->all());

        $data = (new Collection(vec[-1, -3, -2, -4, -5, 0, 5, 3, 1, 2, 4]))
            ->sortDesc();
        self::assertSame(
            dict(vec[5, 4, 3, 2, 1, 0, -1, -2, -3, -4, -5]),
            $data->values()->all(),
        );

        $data = (new Collection(vec['bar-1', 'foo', 'bar-10']))->sortDesc();
        self::assertSame(
            dict(vec['foo', 'bar-10', 'bar-1']),
            $data->values()->all(),
        );

        $data = (new Collection(vec['T2', 'T1', 'T10']))->sortDesc();
        self::assertSame(dict(vec['T2', 'T10', 'T1']), $data->values()->all());
    }

    public function testSortWithCallback(): void {
        $data =
            (new Collection(vec[5, 3, 1, 2, 4]))->sort(($a, $b) ==> $a <=> $b);

        self::assertSame(vec[1, 2, 3, 4, 5], vec($data->all()));
    }

    public function testSortBy(): void {
        $data = new Collection(vec['taylor', 'dayle']);
        $data = $data->sortBy(($x, $_) ==> $x);

        self::assertSame(vec['dayle', 'taylor'], vec($data->all()));

        $data = new Collection(vec['dayle', 'taylor']);
        $data = $data->sortBy(($x, $_) ==> $x, true);

        self::assertSame(vec['taylor', 'dayle'], vec($data->all()));

        $data = new Collection(vec['dayle', 'taylor']);
        $data = $data->sortByDesc(($x, $_) ==> $x);

        self::assertSame(vec['taylor', 'dayle'], vec($data->all()));
    }

    public function testSortByString(): void {
        $data = new Collection(
            vec[dict['name' => 'taylor'], dict['name' => 'dayle']],
        );
        $data = $data->sortBy(($x, $_) ==> $x['name']);

        self::assertSame(
            vec[dict['name' => 'dayle'], dict['name' => 'taylor']],
            vec($data->all()),
        );

        $data = new Collection(
            vec[dict['name' => 'taylor'], dict['name' => 'dayle']],
        );
        $data = $data->sortBy(($x, $_) ==> $x['name'], true);

        self::assertSame(
            vec[dict['name' => 'taylor'], dict['name' => 'dayle']],
            vec($data->all()),
        );
    }

    public function testSortByAlwaysReturnsAssoc(): void {
        $data = new Collection(dict['a' => 'taylor', 'b' => 'dayle']);
        $data = $data->sortBy(($x, $_) ==> $x);

        self::assertSame(dict['b' => 'dayle', 'a' => 'taylor'], $data->all());

        $data = new Collection(vec['taylor', 'dayle']);
        $data = $data->sortBy(($x, $_) ==> $x);

        self::assertSame(dict[1 => 'dayle', 0 => 'taylor'], $data->all());

        $data = new Collection(
            dict['a' => dict['sort' => 2], 'b' => dict['sort' => 1]],
        );
        $data = $data->sortBy(($x, $_) ==> $x['sort']);

        self::assertSame(
            dict['b' => dict['sort' => 1], 'a' => dict['sort' => 2]],
            $data->all(),
        );

        $data = new Collection(vec[dict['sort' => 2], dict['sort' => 1]]);
        $data = $data->sortBy(($x, $_) ==> $x['sort']);

        self::assertSame(
            dict[1 => dict['sort' => 1], 0 => dict['sort' => 2]],
            $data->all(),
        );
    }

    public function testSortKeys(): void {
        $data = new Collection(dict['b' => 'dayle', 'a' => 'taylor']);

        self::assertSame(
            dict['a' => 'taylor', 'b' => 'dayle'],
            $data->sortKeys()->all(),
        );
    }

    public function testSortKeysDesc(): void {
        $data = new Collection(dict['a' => 'taylor', 'b' => 'dayle']);

        self::assertSame(
            dict['b' => 'dayle', 'a' => 'taylor'],
            $data->sortKeysDesc()->all(),
        );
    }

    public function testSortKeysUsing(): void {
        $data = new Collection(dict['B' => 'dayle', 'a' => 'taylor']);

        self::assertSame(
            dict['a' => 'taylor', 'B' => 'dayle'],
            $data->sortKeysUsing(($a, $b) ==> (int)\strnatcasecmp($a, $b))
                ->all(),
        );
    }

    public function testReverse(): void {
        $data = new Collection(vec['zaeed', 'alan']);
        $reversed = $data->reverse();

        self::assertSame(dict[1 => 'alan', 0 => 'zaeed'], $reversed->all());

        $data =
            new Collection(dict['name' => 'taylor', 'framework' => 'laravel']);
        $reversed = $data->reverse();

        self::assertSame(
            dict['framework' => 'laravel', 'name' => 'taylor'],
            $reversed->all(),
        );
    }

    public function testFlip(): void {
        self::assertSame(
            dict[],
            (new Collection(dict<string, string>[]))->flip()->all(),
        );
        self::assertSame(
            dict['taylor' => 'name'],
            (new Collection(dict['name' => 'taylor']))->flip()->all(),
        );

        $data =
            new Collection(dict['name' => 'taylor', 'framework' => 'laravel']);
        self::assertSame(
            dict['taylor' => 'name', 'laravel' => 'framework'],
            $data->flip()->toArray(),
        );
    }

    public function testChunk(): void {
        $data = new Collection(vec[1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
        $data = $data->chunk(3);

        self::assertInstanceOf(Collection::class, $data);
        self::assertInstanceOf(Collection::class, $data->first());
        self::assertCount(4, $data);
        self::assertSame(
            dict[0 => 1, 1 => 2, 2 => 3],
            $data->first()?->toArray(),
        );
        self::assertSame(dict[9 => 10], $data->get(3)?->toArray());
    }

    public function testChunkWhenGivenZeroAsSize(): void {
        $data = new Collection(vec[1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);

        self::assertSame(dict[], $data->chunk(0)->toArray());
    }

    public function testChunkWhenGivenLessThanZero(): void {
        $data = new Collection(vec[1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);

        self::assertSame(dict[], $data->chunk(-1)->toArray());
    }

    public function testChunkPreservingKeys(): void {
        $data = new Collection(
            dict['a' => 1, 'b' => 2, 'c' => 3, 'd' => 4, 'e' => 5],
        );

        self::assertSame(
            dict[
                0 => dict['a' => 1, 'b' => 2],
                1 => dict['c' => 3, 'd' => 4],
                2 => dict['e' => 5],
            ],
            $data->chunk(2)->toArray(),
        );

        $data = new Collection(vec[1, 2, 3, 4, 5]);

        self::assertSame(
            dict[
                0 => dict[0 => 1, 1 => 2],
                1 => dict[0 => 3, 1 => 4],
                2 => dict[0 => 5],
            ],
            $data->chunk(2, false)->toArray(),
        );
    }

    public function testSplitIn(): void {
        $data = new Collection(vec[1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
        $data = $data->splitIn(3);

        self::assertInstanceOf(Collection::class, $data);
        self::assertInstanceOf(Collection::class, $data->first());
        self::assertCount(3, $data);
        self::assertSame(
            dict(vec[1, 2, 3, 4]),
            $data->get(0)?->values()?->toArray(),
        );
        self::assertSame(
            dict(vec[5, 6, 7, 8]),
            $data->get(1)?->values()?->toArray(),
        );
        self::assertSame(
            dict(vec[9, 10]),
            $data->get(2)?->values()?->toArray(),
        );
    }

    public function testChunkWhileOnEqualElements(): void {
        $data = (new Collection(vec['A', 'A', 'B', 'B', 'C', 'C', 'C']))
            ->chunkWhile(
                ($current, $_, $chunk) ==> $chunk->last() === $current,
            );

        self::assertInstanceOf(Collection::class, $data);
        self::assertInstanceOf(Collection::class, $data->first());
        self::assertSame(dict[0 => 'A', 1 => 'A'], $data->first()?->toArray());
        self::assertSame(dict[2 => 'B', 3 => 'B'], $data->get(1)?->toArray());
        self::assertSame(
            dict[4 => 'C', 5 => 'C', 6 => 'C'],
            $data->last()?->toArray(),
        );
    }

    public function testChunkWhileOnContiguouslyIncreasingIntegers(): void {
        $data = (new Collection(vec[1, 4, 9, 10, 11, 12, 15, 16, 19, 20, 21]))
            ->chunkWhile(
                ($current, $_, $chunk) ==>
                    ($chunk->last() ?? 0) + 1 === $current,
            );

        self::assertInstanceOf(Collection::class, $data);
        self::assertInstanceOf(Collection::class, $data->first());
        self::assertSame(dict[0 => 1], $data->first()?->toArray());
        self::assertSame(dict[1 => 4], $data->get(1)?->toArray());
        self::assertSame(
            dict[2 => 9, 3 => 10, 4 => 11, 5 => 12],
            $data->get(2)?->toArray(),
        );
        self::assertSame(dict[6 => 15, 7 => 16], $data->get(3)?->toArray());
        self::assertSame(
            dict[8 => 19, 9 => 20, 10 => 21],
            $data->last()?->toArray(),
        );
    }

    public function testChunkWhilePreservingStringKeys(): void {
        $data = (
            new Collection(
                dict[
                    'a' => 1,
                    'b' => 1,
                    'c' => 2,
                    'd' => 2,
                    'e' => 3,
                    'f' => 3,
                    'g' => 3,
                ],
            )
        )
            ->chunkWhile(
                ($current, $_, $chunk) ==> $chunk->last() === $current,
            );

        self::assertInstanceOf(Collection::class, $data);
        self::assertInstanceOf(Collection::class, $data->first());
        self::assertSame(dict['a' => 1, 'b' => 1], $data->first()?->toArray());
        self::assertSame(dict['c' => 2, 'd' => 2], $data->get(1)?->toArray());
        self::assertSame(
            dict['e' => 3, 'f' => 3, 'g' => 3],
            $data->last()?->toArray(),
        );
    }

    public function testChunkByWithCallback(): void {
        $data = (new Collection(vec[1, 1, 2, 2, 3, 3, 3]))
            ->chunkBy(($value, $_) ==> $value);

        self::assertInstanceOf(Collection::class, $data);
        self::assertInstanceOf(Collection::class, $data->first());
        self::assertSame(dict[0 => 1, 1 => 1], $data->first()?->toArray());
        self::assertSame(dict[2 => 2, 3 => 2], $data->get(1)?->toArray());
        self::assertSame(
            dict[4 => 3, 5 => 3, 6 => 3],
            $data->last()?->toArray(),
        );
    }

    public function testChunkByWithStringKey(): void {
        $data = (
            new Collection(vec[
                dict['parent' => 'a', 'name' => '1'],
                dict['parent' => 'a', 'name' => '2'],
                dict['parent' => 'b', 'name' => '3'],
                dict['parent' => 'b', 'name' => '4'],
                dict['parent' => 'a', 'name' => '5'],
            ])
        )->chunkBy(($x, $_) ==> $x['parent']);

        self::assertInstanceOf(Collection::class, $data);
        self::assertCount(3, $data);
        self::assertSame(
            dict[
                0 => dict['parent' => 'a', 'name' => '1'],
                1 => dict['parent' => 'a', 'name' => '2'],
            ],
            $data->first()?->values()?->toArray(),
        );
        self::assertSame(
            dict[
                0 => dict['parent' => 'b', 'name' => '3'],
                1 => dict['parent' => 'b', 'name' => '4'],
            ],
            $data->get(1)?->values()?->toArray(),
        );
        self::assertSame(
            dict[0 => dict['parent' => 'a', 'name' => '5']],
            $data->last()?->values()?->toArray(),
        );
    }

    public function testChunkByPreservesKeys(): void {
        $data = (
            new Collection(
                dict['a' => 1, 'b' => 1, 'c' => 2, 'd' => 2, 'e' => 1],
            )
        )
            ->chunkBy(($value, $_) ==> $value);

        self::assertInstanceOf(Collection::class, $data);
        self::assertCount(3, $data);
        self::assertSame(dict['a' => 1, 'b' => 1], $data->first()?->toArray());
        self::assertSame(dict['c' => 2, 'd' => 2], $data->get(1)?->toArray());
        self::assertSame(dict['e' => 1], $data->last()?->toArray());
    }

    public function testChunkByWithEmptyCollection(): void {
        $data = (new Collection(vec<dict<string, string>>[]))
            ->chunkBy(($x, $_) ==> idx($x, 'key'));

        self::assertInstanceOf(Collection::class, $data);
        self::assertCount(0, $data);
    }

    public function testChunkByWithSingleItem(): void {
        $data = (new Collection(vec[dict['key' => 'a']]))
            ->chunkBy(($x, $_) ==> $x['key']);

        self::assertInstanceOf(Collection::class, $data);
        self::assertCount(1, $data);
        self::assertSame(
            dict[0 => dict['key' => 'a']],
            $data->first()?->values()?->toArray(),
        );
    }

    public function testEvery(): void {
        $c = new Collection(vec<dict<string, int>>[]);
        self::assertTrue($c->every(($_, $_) ==> false));

        $c = new Collection(
            vec[dict['age' => 18], dict['age' => 20], dict['age' => 20]],
        );
        self::assertFalse($c->every(($item, $_) ==> $item['age'] === 18));
        self::assertTrue($c->every(($item, $_) ==> $item['age'] >= 18));
        self::assertFalse($c->every(($item, $_) ==> $item['age'] >= 20));

        $c = new Collection(vec[null, null]);
        self::assertTrue($c->every(($item, $_) ==> $item === null));

        $c =
            new Collection(vec[dict['active' => true], dict['active' => true]]);
        self::assertTrue($c->every(($item, $_) ==> $item['active']));
        self::assertFalse(
            $c->concat(vec[dict['active' => false]])
                ->every(($item, $_) ==> $item['active']),
        );
    }

    public function testExcept(): void {
        $data = new Collection(dict[
            'first' => 'Taylor',
            'last' => 'Otwell',
            'email' => 'taylorotwell@gmail.com',
        ]);

        self::assertSame(
            dict['first' => 'Taylor'],
            $data->except(vec['last', 'email', 'missing'])->all(),
        );
        self::assertSame(
            dict['first' => 'Taylor'],
            $data->except(Collection::make(vec['last', 'email', 'missing']))
                ->all(),
        );

        self::assertSame(
            dict['first' => 'Taylor', 'email' => 'taylorotwell@gmail.com'],
            $data->except(vec['last'])->all(),
        );
        self::assertSame(
            dict['first' => 'Taylor', 'email' => 'taylorotwell@gmail.com'],
            $data->except(Collection::make(vec['last']))->all(),
        );
    }

    public function testExceptSelf(): void {
        $data = new Collection(dict['first' => 'Taylor', 'last' => 'Otwell']);
        self::assertSame(
            dict['first' => 'Taylor', 'last' => 'Otwell'],
            $data->except($data)->all(),
        );
    }

    public function testPluckWithDotNotation(): void {
        $data = new Collection(vec[
            shape(
                'name' => 'amir',
                'skill' => shape('backend' => vec['php', 'python']),
            ),
            shape(
                'name' => 'taylor',
                'skill' => shape('backend' => vec['php', 'asp', 'java']),
            ),
        ]);

        self::assertSame(
            dict[0 => vec['php', 'python'], 1 => vec['php', 'asp', 'java']],
            $data->pluck($row ==> $row['skill']['backend'])->all(),
        );
    }

    public function testPluckWithClosure(): void {
        $data = new Collection(vec[
            shape(
                'name' => 'amir',
                'skill' => shape('backend' => vec['php', 'python']),
            ),
            shape(
                'name' => 'taylor',
                'skill' => shape('backend' => vec['php', 'asp', 'java']),
            ),
        ]);

        self::assertSame(
            dict[0 => 'amir (verified)', 1 => 'taylor (verified)'],
            $data->pluck($row ==> $row['name'].' (verified)')->all(),
        );
        self::assertSame(
            dict['php/python' => 'amir', 'php/asp/java' => 'taylor'],
            $data->pluck(
                $row ==> $row['name'],
                $row ==> Str\join($row['skill']['backend'], '/'),
            )
                ->all(),
        );
    }

    public function testPluckDuplicateKeysExist(): void {
        $data = new Collection(vec[
            dict['brand' => 'Tesla', 'color' => 'red'],
            dict['brand' => 'Pagani', 'color' => 'white'],
            dict['brand' => 'Tesla', 'color' => 'black'],
            dict['brand' => 'Pagani', 'color' => 'orange'],
        ]);

        self::assertSame(
            dict['Tesla' => 'black', 'Pagani' => 'orange'],
            $data->pluck($x ==> $x['color'], $x ==> $x['brand'])->all(),
        );
    }

    public function testHas(): void {
        $data = new Collection(dict<string, arraykey>[
            'id' => 1,
            'first' => 'Hello',
            'second' => 'World',
        ]);
        self::assertTrue($data->has('first'));
        self::assertFalse($data->has('third'));
        self::assertTrue($data->has(...vec['first', 'second']));
        self::assertFalse($data->has(...vec['third', 'first']));
        self::assertTrue($data->has('first', 'second'));
    }

    public function testHasAny(): void {
        $data = new Collection(dict<string, arraykey>[
            'id' => 1,
            'first' => 'Hello',
            'second' => 'World',
        ]);

        self::assertTrue($data->hasAny('first'));
        self::assertFalse($data->hasAny('third'));
        self::assertTrue($data->hasAny(...vec['first', 'second']));
        self::assertTrue($data->hasAny(...vec['first', 'fourth']));
        self::assertFalse($data->hasAny(...vec['third', 'fourth']));
        self::assertFalse($data->hasAny('third', 'fourth'));
        self::assertFalse($data->hasAny());
    }

    public function testImplode(): void {
        $data = new Collection(vec[
            dict['name' => 'taylor', 'email' => 'foo'],
            dict['name' => 'dayle', 'email' => 'bar'],
        ]);
        self::assertSame(
            'foobar',
            $data->implode('', ($x, $_) ==> $x['email']),
        );
        self::assertSame(
            'foo,bar',
            $data->implode(',', ($x, $_) ==> $x['email']),
        );

        $data = new Collection(vec['taylor', 'dayle']);
        self::assertSame('taylordayle', $data->implode(''));
        self::assertSame('taylor,dayle', $data->implode(','));

        $data = new Collection(vec[
            dict[
                'name' => new Stringable('taylor'),
                'email' => new Stringable('foo'),
            ],
            dict[
                'name' => new Stringable('dayle'),
                'email' => new Stringable('bar'),
            ],
        ]);
        self::assertSame(
            'foobar',
            $data->implode('', ($x, $_) ==> $x['email']),
        );
        self::assertSame(
            'foo,bar',
            $data->implode(',', ($x, $_) ==> $x['email']),
        );

        $data = new Collection(
            vec[new Stringable('taylor'), new Stringable('dayle')],
        );
        self::assertSame('taylordayle', $data->implode(''));
        self::assertSame('taylor,dayle', $data->implode(','));
        self::assertSame('taylor_dayle', $data->implode('_'));

        $data = new Collection(vec[
            dict['name' => 'taylor', 'email' => 'foo'],
            dict['name' => 'dayle', 'email' => 'bar'],
        ]);
        self::assertSame(
            'taylor-foodayle-bar',
            $data->implode(
                '',
                ($user, $_) ==> $user['name'].'-'.$user['email'],
            ),
        );
        self::assertSame(
            'taylor-foo,dayle-bar',
            $data->implode(
                ',',
                ($user, $_) ==> $user['name'].'-'.$user['email'],
            ),
        );
    }

    public function testTake(): void {
        $data = new Collection(vec['taylor', 'dayle', 'shawn']);
        $data = $data->take(2);
        self::assertSame(dict[0 => 'taylor', 1 => 'dayle'], $data->all());
    }

    public function testGetOrPut(): void {
        $data = new Collection(dict['name' => 'taylor', 'email' => 'foo']);

        self::assertSame('taylor', $data->getOrPut('name', () ==> 'unused'));

        self::assertSame('foo', $data->getOrPut('email', () ==> 'unused'));

        self::assertSame('male', $data->getOrPut('gender', () ==> 'male'));

        self::assertSame('taylor', $data->get('name'));
        self::assertSame('foo', $data->get('email'));
        self::assertSame('male', $data->get('gender'));
    }

    public function testPut(): void {
        $data = new Collection(dict['name' => 'taylor', 'email' => 'foo']);
        $data = $data->put('name', 'dayle');
        self::assertSame(
            dict['name' => 'dayle', 'email' => 'foo'],
            $data->all(),
        );
    }

    public function testRandom(): void {
        $data = new Collection(vec[1, 2, 3, 4, 5, 6]);

        $random = $data->random();
        self::assertContains($random, $data->all());
    }

    public function testTakeLast(): void {
        $data = new Collection(vec['taylor', 'dayle', 'shawn']);
        $data = $data->take(-2);
        self::assertSame(dict[1 => 'dayle', 2 => 'shawn'], $data->all());
    }

    public function testTakeLastWithLimitGreaterThanCollectionSize(): void {
        $data = new Collection(vec['taylor', 'dayle', 'shawn']);
        $data = $data->take(-5);
        self::assertSame(
            dict[0 => 'taylor', 1 => 'dayle', 2 => 'shawn'],
            $data->all(),
        );
    }

    public function testTakeUntilUsingCallback(): void {
        $data = new Collection(vec[1, 2, 3, 4]);

        $data = $data->takeUntil(($item, $_) ==> $item >= 3);

        self::assertSame(dict[0 => 1, 1 => 2], $data->toArray());
    }

    public function testTakeUntilReturnsAllItemsForUnmetValue(): void {
        $data = new Collection(vec[1, 2, 3, 4]);

        $actual = $data->takeUntil(($item, $_) ==> $item >= 99);

        self::assertSame($data->toArray(), $actual->toArray());
    }

    public function testTakeWhileUsingCallback(): void {
        $data = new Collection(vec[1, 2, 3, 4]);

        $data = $data->takeWhile(($item, $_) ==> $item < 3);

        self::assertSame(dict[0 => 1, 1 => 2], $data->toArray());
    }

    public function testTakeWhileReturnsNoItemsForUnmetValue(): void {
        $data = new Collection(vec[1, 2, 3, 4]);

        $actual = $data->takeWhile(($item, $_) ==> $item === 99);

        self::assertSame(dict[], $actual->toArray());
    }

    public function testMakeMethodFromNull(): void {
        $data = Collection::make();
        self::assertSame(dict[], $data->all());
    }

    public function testMakeMethodFromCollection(): void {
        $firstCollection = Collection::make(dict['foo' => 'bar']);
        $secondCollection = Collection::make($firstCollection->all());
        self::assertSame(dict['foo' => 'bar'], $secondCollection->all());
    }

    public function testMakeMethodFromArray(): void {
        $data = Collection::make(dict['foo' => 'bar']);
        self::assertSame(dict['foo' => 'bar'], $data->all());
    }

    public function testWrapWithScalar(): void {
        $data = Collection::wrap('foo');
        self::assertSame(dict[0 => 'foo'], $data->all());
    }

    public function testWrapWithArray(): void {
        $data = Collection::wrap(vec['foo']);
        self::assertSame(dict[0 => 'foo'], $data->all());
    }

    public function testWrapWithArrayable(): void {
        $o = new CollectionTestArrayable(dict['foo' => 'bar']);
        $data = Collection::wrap($o);
        self::assertSame(dict[0 => $o], $data->all());
    }

    public function testWrapWithJsonable(): void {
        $o = new CollectionTestJsonable();
        $data = Collection::wrap($o);
        self::assertSame(dict[0 => $o], $data->all());
    }

    public function testWrapWithJsonSerialize(): void {
        $o = new CollectionTestJsonSerializeToString();
        $data = Collection::wrap($o);
        self::assertSame(dict[0 => $o], $data->all());
    }

    public function testWrapWithCollectionClass(): void {
        $data = Collection::wrap(Collection::make(vec['foo']));
        self::assertSame(dict[0 => 'foo'], $data->all());
    }

    public function testUnwrapCollection(): void {
        $data = new Collection(vec['foo']);
        self::assertSame(dict[0 => 'foo'], Collection::unwrap($data));
    }

    public function testUnwrapCollectionWithArray(): void {
        self::assertSame(vec['foo'], Collection::unwrap(vec['foo']));
    }

    public function testUnwrapCollectionWithScalar(): void {
        self::assertSame('foo', Collection::unwrap('foo'));
    }

    public function testEmptyMethod(): void {
        $collection = Collection::empty();

        self::assertCount(0, $collection->all());
    }

    public function testTimesMethod(): void {
        $two = Collection::times(2, $number ==> 'slug-'.$number);

        $zero = Collection::times(0, $number ==> 'slug-'.$number);

        $negative = Collection::times(-4, $number ==> 'slug-'.$number);

        $range = Collection::times(5, $number ==> $number);

        self::assertSame(dict[0 => 'slug-1', 1 => 'slug-2'], $two->all());
        self::assertTrue($zero->isEmpty());
        self::assertTrue($negative->isEmpty());
        self::assertSame(dict(Vec\range(1, 5)), $range->all());
    }

    public function testRangeMethod(): void {
        self::assertSame(
            dict(vec[1, 2, 3, 4, 5]),
            Collection::range(1, 5)->all(),
        );

        self::assertSame(
            dict(vec[-2, -1, 0, 1, 2]),
            Collection::range(-2, 2)->all(),
        );

        self::assertSame(
            dict(vec[-4, -3, -2]),
            Collection::range(-4, -2)->all(),
        );

        self::assertSame(
            dict(vec[5, 4, 3, 2, 1]),
            Collection::range(5, 1)->all(),
        );

        self::assertSame(
            dict(vec[2, 1, 0, -1, -2]),
            Collection::range(2, -2)->all(),
        );

        self::assertSame(
            dict(vec[-2, -3, -4]),
            Collection::range(-2, -4)->all(),
        );
    }

    public function testFromJson(): void {
        $array = dict['foo' => 'bar', 'baz' => 'quz'];
        $json = \json_encode($array) as string;

        $instance = Collection::fromJson($json);

        self::assertSame($array, $instance->toArray());
    }

    public function testFromJsonWithDepth(): void {
        $json = \json_encode(
            dict['foo' => dict['baz' => vec['quz']], 'bar' => 'baz'],
        ) as string;

        self::assertThrows(
            \UnexpectedValueException::class,
            () ==> Collection::fromJson($json, 1),
        );
    }

    public function testFromJsonWithFlags(): void {
        $instance = Collection::fromJson(
            '{"int":99999999999999999999999}',
            512,
            \JSON_BIGINT_AS_STRING,
        );

        self::assertSame(
            dict['int' => '99999999999999999999999'],
            $instance->toArray(),
        );
    }

    public function testConstructMethodFromNull(): void {
        $data = new Collection();
        self::assertSame(dict[], $data->all());
    }

    public function testConstructMethodFromCollection(): void {
        $firstCollection = new Collection(dict['foo' => 'bar']);
        $secondCollection = new Collection($firstCollection->all());
        self::assertSame(dict['foo' => 'bar'], $secondCollection->all());
    }

    public function testConstructMethodFromArray(): void {
        $data = new Collection(dict['foo' => 'bar']);
        self::assertSame(dict['foo' => 'bar'], $data->all());
    }

    public function testSplice(): void {
        $data = new Collection(vec['foo', 'baz']);
        $data->splice(1);
        self::assertSame(dict[0 => 'foo'], $data->all());

        $data = new Collection(vec['foo', 'baz']);
        $data->splice(1, 0, vec['bar']);
        self::assertSame(
            dict[0 => 'foo', 1 => 'bar', 2 => 'baz'],
            $data->all(),
        );

        $data = new Collection(vec['foo', 'baz']);
        $data->splice(1, 1);
        self::assertSame(dict[0 => 'foo'], $data->all());

        $data = new Collection(vec['foo', 'baz']);
        $cut = $data->splice(1, 1, vec['bar']);
        self::assertSame(dict[0 => 'foo', 1 => 'bar'], $data->all());
        self::assertSame(dict[0 => 'baz'], $cut->all());

        $data = new Collection(vec['foo', 'baz']);
        $data->splice(1, 0, new Collection(vec['bar']));
        self::assertSame(
            dict[0 => 'foo', 1 => 'bar', 2 => 'baz'],
            $data->all(),
        );
    }

    public function testMap(): void {
        $data = new Collection(vec[1, 2, 3]);
        $mapped = $data->map(($item, $_) ==> $item * 2);
        self::assertSame(dict(vec[2, 4, 6]), $mapped->all());
        self::assertSame(dict(vec[1, 2, 3]), $data->all());

        $data = new Collection(dict['first' => 'taylor', 'last' => 'otwell']);
        $data = $data->map(($item, $key) ==> $key.'-'.\strrev($item));
        self::assertSame(
            dict['first' => 'first-rolyat', 'last' => 'last-llewto'],
            $data->all(),
        );
    }

    public function testMapSpread(): void {
        $c = new Collection(vec[vec<arraykey>[1, 'a'], vec<arraykey>[2, 'b']]);

        $result = $c->mapSpread(
            (mixed ...$args) ==> (string)($args[0] as arraykey).
                '-'.
                (string)($args[1] as arraykey),
        );
        self::assertSame(dict[0 => '1-a', 1 => '2-b'], $result->all());

        $result = $c->mapSpread(
            (mixed ...$args) ==> (string)($args[0] as arraykey).
                '-'.
                (string)($args[1] as arraykey).
                '-'.
                (string)($args[2] as arraykey),
        );
        self::assertSame(dict[0 => '1-a-0', 1 => '2-b-1'], $result->all());

        $c = new Collection(vec[
            new Collection(vec<arraykey>[1, 'a']),
            new Collection(vec<arraykey>[2, 'b']),
        ]);
        $result = $c->mapSpread(
            (mixed ...$args) ==> (string)($args[0] as arraykey).
                '-'.
                (string)($args[1] as arraykey).
                '-'.
                (string)($args[2] as arraykey),
        );
        self::assertSame(dict[0 => '1-a-0', 1 => '2-b-1'], $result->all());
    }

    public function testFlatMap(): void {
        $data = new Collection(vec[
            shape(
                'name' => 'taylor',
                'hobbies' => vec['programming', 'basketball'],
            ),
            shape('name' => 'adam', 'hobbies' => vec['music', 'powerlifting']),
        ]);
        $data = $data->flatMap(($person, $_) ==> $person['hobbies']);
        self::assertSame(
            dict(vec['programming', 'basketball', 'music', 'powerlifting']),
            $data->all(),
        );
    }

    public function testMapToDictionary(): void {
        $data = new Collection(vec[
            shape('id' => 1, 'name' => 'A'),
            shape('id' => 2, 'name' => 'B'),
            shape('id' => 3, 'name' => 'C'),
            shape('id' => 4, 'name' => 'B'),
        ]);

        $groups = $data->mapToDictionary(
            ($item, $_) ==> tuple($item['name'], $item['id']),
        );

        self::assertInstanceOf(Collection::class, $groups);
        self::assertSame(
            dict['A' => vec[1], 'B' => vec[2, 4], 'C' => vec[3]],
            $groups->toArray(),
        );
        self::assertIsArray($groups->get('A'));
    }

    public function testMapToDictionaryWithNumericKeys(): void {
        $data = new Collection(vec[1, 2, 3, 2, 1]);

        $groups = $data->mapToDictionary(($item, $key) ==> tuple($item, $key));

        self::assertSame(
            dict[1 => vec[0, 4], 2 => vec[1, 3], 3 => vec[2]],
            $groups->toArray(),
        );
    }

    public function testMapToGroups(): void {
        $data = new Collection(vec[
            shape('id' => 1, 'name' => 'A'),
            shape('id' => 2, 'name' => 'B'),
            shape('id' => 3, 'name' => 'C'),
            shape('id' => 4, 'name' => 'B'),
        ]);

        $groups = $data->mapToGroups(
            ($item, $_) ==> tuple($item['name'], $item['id']),
        );

        self::assertInstanceOf(Collection::class, $groups);
        self::assertSame(
            dict[
                'A' => dict[0 => 1],
                'B' => dict[0 => 2, 1 => 4],
                'C' => dict[0 => 3],
            ],
            $groups->toArray(),
        );
        self::assertInstanceOf(Collection::class, $groups->get('A'));
    }

    public function testMapToGroupsWithNumericKeys(): void {
        $data = new Collection(vec[1, 2, 3, 2, 1]);

        $groups = $data->mapToGroups(($item, $key) ==> tuple($item, $key));

        self::assertSame(
            dict[
                1 => dict[0 => 0, 1 => 4],
                2 => dict[0 => 1, 1 => 3],
                3 => dict[0 => 2],
            ],
            $groups->toArray(),
        );
        self::assertSame(dict(vec[1, 2, 3, 2, 1]), $data->all());
    }

    public function testMapWithKeys(): void {
        $data = new Collection(vec[
            shape('name' => 'Blastoise', 'type' => 'Water', 'idx' => 9),
            shape('name' => 'Charmander', 'type' => 'Fire', 'idx' => 4),
            shape('name' => 'Dragonair', 'type' => 'Dragon', 'idx' => 148),
        ]);
        $data = $data->mapWithKeys(
            ($pokemon, $_) ==> dict[$pokemon['name'] => $pokemon['type']],
        );
        self::assertSame(
            dict[
                'Blastoise' => 'Water',
                'Charmander' => 'Fire',
                'Dragonair' => 'Dragon',
            ],
            $data->all(),
        );
    }

    public function testMapWithKeysIntegerKeys(): void {
        $data = new Collection(vec[
            shape('id' => 1, 'name' => 'A'),
            shape('id' => 3, 'name' => 'B'),
            shape('id' => 2, 'name' => 'C'),
        ]);
        $data = $data->mapWithKeys(($item, $_) ==> dict[$item['id'] => $item]);
        self::assertSame(dict(vec[1, 3, 2]), $data->keys()->all());
    }

    public function testMapWithKeysMultipleRows(): void {
        $data = new Collection(vec[
            shape('id' => 1, 'name' => 'A'),
            shape('id' => 2, 'name' => 'B'),
            shape('id' => 3, 'name' => 'C'),
        ]);
        $data = $data->mapWithKeys(
            ($item, $_) ==> dict<arraykey, arraykey>[
                $item['id'] => $item['name'],
                $item['name'] => $item['id'],
            ],
        );
        self::assertSame(
            dict[
                1 => 'A',
                'A' => 1,
                2 => 'B',
                'B' => 2,
                3 => 'C',
                'C' => 3,
            ],
            $data->all(),
        );
    }

    public function testMapWithKeysCallbackKey(): void {
        $data = new Collection(dict[
            3 => shape('id' => 1, 'name' => 'A'),
            5 => shape('id' => 3, 'name' => 'B'),
            4 => shape('id' => 2, 'name' => 'C'),
        ]);
        $data = $data->mapWithKeys(($item, $key) ==> dict[$key => $item['id']]);
        self::assertSame(dict(vec[3, 5, 4]), $data->keys()->all());
    }

    public function testMapInto(): void {
        $data = new Collection(vec['first', 'second']);

        $data = $data->mapInto(
            ($value, $_) ==> new CollectionTestMapIntoObject($value),
        );

        self::assertSame('first', $data->get(0)?->value);
        self::assertSame('second', $data->get(1)?->value);
    }

    public function testMapIntoWithIntBackedEnums(): void {
        $data = new Collection(vec[1, 2]);

        $data = $data->mapInto(
            ($value, $_) ==> CollectionTestBackedEnum::assert($value),
        );

        self::assertSame(CollectionTestBackedEnum::A, $data->get(0));
        self::assertSame(CollectionTestBackedEnum::B, $data->get(1));
    }

    public function testMapIntoWithStringBackedEnums(): void {
        $data = new Collection(vec['A', 'B']);

        $data = $data->mapInto(
            ($value, $_) ==> CollectionTestStringBackedEnum::assert($value),
        );

        self::assertSame(CollectionTestStringBackedEnum::A, $data->get(0));
        self::assertSame(CollectionTestStringBackedEnum::B, $data->get(1));
    }

    public function testNth(): void {
        $data = new Collection(dict[
            6 => 'a',
            4 => 'b',
            7 => 'c',
            1 => 'd',
            5 => 'e',
            3 => 'f',
        ]);

        self::assertSame(dict(vec['a', 'e']), $data->nth(4)->all());
        self::assertSame(dict(vec['b', 'f']), $data->nth(4, 1)->all());
        self::assertSame(dict(vec['c']), $data->nth(4, 2)->all());
        self::assertSame(dict(vec['d']), $data->nth(4, 3)->all());
        self::assertSame(dict(vec['c', 'e']), $data->nth(2, 2)->all());
        self::assertSame(
            dict(vec['c', 'd', 'e', 'f']),
            $data->nth(1, 2)->all(),
        );
        self::assertSame(dict(vec['e', 'f']), $data->nth(1, -2)->all());
        self::assertSame(dict(vec['c', 'e']), $data->nth(2, -4)->all());
        self::assertSame(dict(vec['e']), $data->nth(4, -2)->all());
        self::assertSame(dict(vec['e']), $data->nth(2, -2)->all());
    }

    public function testNthThrowsExceptionForInvalidStep(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> (new Collection(vec[1, 2, 3]))->nth(0)->all(),
            'Step value must be at least 1.',
        );
    }

    public function testNthThrowsExceptionForNegativeStep(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> (new Collection(vec[1, 2, 3]))->nth(-1)->all(),
            'Step value must be at least 1.',
        );
    }

    public function testSplitThrowsExceptionForInvalidNumberOfGroups(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> (new Collection(vec[1, 2, 3]))->split(0),
            'Number of groups must be at least 1.',
        );
    }

    public function testSplitThrowsExceptionForNegativeNumberOfGroups(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> (new Collection(vec[1, 2, 3]))->split(-1),
            'Number of groups must be at least 1.',
        );
    }

    public function testSplitInThrowsExceptionForInvalidNumberOfGroups(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> (new Collection(vec[1, 2, 3]))->splitIn(0),
            'Number of groups must be at least 1.',
        );
    }

    public function testSplitInThrowsExceptionForNegativeNumberOfGroups(
    ): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> (new Collection(vec[1, 2, 3]))->splitIn(-1),
            'Number of groups must be at least 1.',
        );
    }

    public function testMapWithKeysOverwritingKeys(): void {
        $data = new Collection(vec[
            shape('id' => 1, 'name' => 'A'),
            shape('id' => 2, 'name' => 'B'),
            shape('id' => 1, 'name' => 'C'),
        ]);
        $data = $data->mapWithKeys(
            ($item, $_) ==> dict[$item['id'] => $item['name']],
        );
        self::assertSame(dict[1 => 'C', 2 => 'B'], $data->all());
    }

    public function testTransform(): void {
        $data = new Collection(dict['first' => 'taylor', 'last' => 'otwell']);
        $data->transform(($item, $key) ==> $key.'-'.\strrev($item));
        self::assertSame(
            dict['first' => 'first-rolyat', 'last' => 'last-llewto'],
            $data->all(),
        );
    }

    public function testGroupByAttribute(): void {
        $data = new Collection(vec[
            shape('rating' => 1, 'url' => '1'),
            shape('rating' => 1, 'url' => '1'),
            shape('rating' => 2, 'url' => '2'),
        ]);

        $result = $data->groupBy(($x, $_) ==> $x['rating']);
        self::assertSame(
            dict[
                1 => dict[
                    0 => shape('rating' => 1, 'url' => '1'),
                    1 => shape('rating' => 1, 'url' => '1'),
                ],
                2 => dict[0 => shape('rating' => 2, 'url' => '2')],
            ],
            $result->toArray(),
        );

        $result = $data->groupBy(($x, $_) ==> $x['url']);
        self::assertSame(
            dict[
                '1' => dict[
                    0 => shape('rating' => 1, 'url' => '1'),
                    1 => shape('rating' => 1, 'url' => '1'),
                ],
                '2' => dict[0 => shape('rating' => 2, 'url' => '2')],
            ],
            $result->toArray(),
        );
    }

    public function testGroupByAttributeWithEnumKey(): void {
        $payload = vec<dict<string, arraykey>>[
            dict['name' => CollectionTestEnum::A, 'url' => '1'],
            dict['name' => CollectionTestBackedEnum::A, 'url' => '1'],
            dict['name' => CollectionTestStringBackedEnum::A, 'url' => '2'],
        ];
        $data = new Collection($payload);

        $result = $data->groupBy(($x, $_) ==> $x['name']);
        self::assertSame(
            dict[
                'A' => dict[0 => $payload[0], 1 => $payload[2]],
                1 => dict[0 => $payload[1]],
            ],
            $result->toArray(),
        );

        $result = $data->groupBy(($x, $_) ==> $x['url']);
        self::assertSame(
            dict[
                '1' => dict[0 => $payload[0], 1 => $payload[1]],
                '2' => dict[0 => $payload[2]],
            ],
            $result->toArray(),
        );
    }

    public function testGroupByCallable(): void {
        $data = new Collection(vec[
            shape('rating' => 1, 'url' => '1'),
            shape('rating' => 1, 'url' => '1'),
            shape('rating' => 2, 'url' => '2'),
        ]);

        $result = $data->groupBy(($value, $_) ==> $this->sortByRating($value));
        self::assertSame(
            dict[
                1 => dict[
                    0 => shape('rating' => 1, 'url' => '1'),
                    1 => shape('rating' => 1, 'url' => '1'),
                ],
                2 => dict[0 => shape('rating' => 2, 'url' => '2')],
            ],
            $result->toArray(),
        );

        $result = $data->groupBy(($value, $_) ==> $this->sortByUrl($value));
        self::assertSame(
            dict[
                '1' => dict[
                    0 => shape('rating' => 1, 'url' => '1'),
                    1 => shape('rating' => 1, 'url' => '1'),
                ],
                '2' => dict[0 => shape('rating' => 2, 'url' => '2')],
            ],
            $result->toArray(),
        );
    }

    private function sortByRating(
        shape('rating' => int, 'url' => string) $value,
    ): int {
        return $value['rating'];
    }

    private function sortByUrl(
        shape('rating' => int, 'url' => string) $value,
    ): string {
        return $value['url'];
    }

    public function testGroupByAttributeWithBackedEnumKey(): void {
        $data = new Collection(vec[
            shape('rating' => CollectionTestBackedEnum::A, 'url' => '1'),
            shape('rating' => CollectionTestBackedEnum::B, 'url' => '1'),
        ]);

        $result = $data->groupBy(($x, $_) ==> $x['rating']);
        self::assertSame(
            dict[
                1 => dict[
                    0 => shape(
                        'rating' => CollectionTestBackedEnum::A,
                        'url' => '1',
                    ),
                ],
                2 => dict[
                    0 => shape(
                        'rating' => CollectionTestBackedEnum::B,
                        'url' => '1',
                    ),
                ],
            ],
            $result->toArray(),
        );
    }

    public function testGroupByAttributePreservingKeys(): void {
        $data = new Collection(dict[
            10 => shape('rating' => 1, 'url' => '1'),
            20 => shape('rating' => 1, 'url' => '1'),
            30 => shape('rating' => 2, 'url' => '2'),
        ]);

        $result = $data->groupBy(($x, $_) ==> $x['rating'], true);

        $expected_result = dict[
            1 => dict[
                10 => shape('rating' => 1, 'url' => '1'),
                20 => shape('rating' => 1, 'url' => '1'),
            ],
            2 => dict[30 => shape('rating' => 2, 'url' => '2')],
        ];

        self::assertSame($expected_result, $result->toArray());
    }

    public function testGroupByClosureWhereItemsHaveSingleGroup(): void {
        $data = new Collection(vec[
            shape('rating' => 1, 'url' => '1'),
            shape('rating' => 1, 'url' => '1'),
            shape('rating' => 2, 'url' => '2'),
        ]);

        $result = $data->groupBy(($item, $_) ==> $item['rating']);

        self::assertSame(
            dict[
                1 => dict[
                    0 => shape('rating' => 1, 'url' => '1'),
                    1 => shape('rating' => 1, 'url' => '1'),
                ],
                2 => dict[0 => shape('rating' => 2, 'url' => '2')],
            ],
            $result->toArray(),
        );
    }

    public function testGroupByClosureWhereItemsHaveSingleGroupPreservingKeys(
    ): void {
        $data = new Collection(dict[
            10 => shape('rating' => 1, 'url' => '1'),
            20 => shape('rating' => 1, 'url' => '1'),
            30 => shape('rating' => 2, 'url' => '2'),
        ]);

        $result = $data->groupBy(($item, $_) ==> $item['rating'], true);

        $expected_result = dict[
            1 => dict[
                10 => shape('rating' => 1, 'url' => '1'),
                20 => shape('rating' => 1, 'url' => '1'),
            ],
            2 => dict[30 => shape('rating' => 2, 'url' => '2')],
        ];

        self::assertSame($expected_result, $result->toArray());
    }

    public function testKeyByAttribute(): void {
        $data = new Collection(vec[
            shape('rating' => 1, 'name' => '1'),
            shape('rating' => 2, 'name' => '2'),
            shape('rating' => 3, 'name' => '3'),
        ]);

        $result = $data->keyBy(($x, $_) ==> $x['rating']);
        self::assertSame(
            dict[
                1 => shape('rating' => 1, 'name' => '1'),
                2 => shape('rating' => 2, 'name' => '2'),
                3 => shape('rating' => 3, 'name' => '3'),
            ],
            $result->all(),
        );

        $result = $data->keyBy(($item, $_) ==> $item['rating'] * 2);
        self::assertSame(
            dict[
                2 => shape('rating' => 1, 'name' => '1'),
                4 => shape('rating' => 2, 'name' => '2'),
                6 => shape('rating' => 3, 'name' => '3'),
            ],
            $result->all(),
        );
    }

    public function testKeyByBackedEnum(): void {
        $data = new Collection(vec[
            shape('id' => 1, 'status' => CollectionTestStringBackedEnum::A),
            shape('id' => 2, 'status' => CollectionTestStringBackedEnum::B),
        ]);

        self::assertSame(
            dict[
                'A' => shape(
                    'id' => 1,
                    'status' => CollectionTestStringBackedEnum::A,
                ),
                'B' => shape(
                    'id' => 2,
                    'status' => CollectionTestStringBackedEnum::B,
                ),
            ],
            $data->keyBy(($x, $_) ==> $x['status'])->all(),
        );
    }

    public function testKeyByClosure(): void {
        $data = new Collection(vec[
            shape(
                'firstname' => 'Taylor',
                'lastname' => 'Otwell',
                'locale' => 'US',
            ),
            shape(
                'firstname' => 'Lucas',
                'lastname' => 'Michot',
                'locale' => 'FR',
            ),
        ]);
        $result = $data->keyBy(
            ($item, $key) ==>
                Str\lowercase($key.'-'.$item['firstname'].$item['lastname']),
        );
        self::assertSame(
            dict[
                '0-taylorotwell' => shape(
                    'firstname' => 'Taylor',
                    'lastname' => 'Otwell',
                    'locale' => 'US',
                ),
                '1-lucasmichot' => shape(
                    'firstname' => 'Lucas',
                    'lastname' => 'Michot',
                    'locale' => 'FR',
                ),
            ],
            $result->all(),
        );
    }

    public function testContains(): void {
        $c = new Collection(vec[1, 3, 5]);

        self::assertTrue($c->contains(1));
        self::assertTrue($c->contains('1'));
        self::assertFalse($c->contains(2));
        self::assertFalse($c->contains('2'));

        $c = new Collection(vec['1']);
        self::assertTrue($c->contains('1'));
        self::assertTrue($c->contains(1));

        $c = new Collection(vec[null]);
        self::assertTrue($c->contains(false));
        self::assertTrue($c->contains(null));
        self::assertTrue($c->contains(vec[]));
        self::assertTrue($c->contains(0));
        self::assertTrue($c->contains(''));

        $c = new Collection(vec[0]);
        self::assertTrue($c->contains(0));
        self::assertTrue($c->contains('0'));
        self::assertTrue($c->contains(false));
        self::assertTrue($c->contains(null));

        self::assertTrue($c->some(($value, $_) ==> $value < 5));
        self::assertFalse($c->some(($value, $_) ==> $value > 5));

        $c = new Collection(
            vec<mixed>['date', 'class', new CollectionTestFoo(50)],
        );

        self::assertTrue($c->contains('date'));
        self::assertTrue($c->contains('class'));
        self::assertFalse($c->contains('foo'));

        $c = new Collection(vec[null, 1, 2]);

        self::assertTrue($c->some(($value, $_) ==> $value is null));
    }

    public function testDoesntContain(): void {
        $c = new Collection(vec[1, 3, 5]);

        self::assertFalse($c->doesntContain(1));
        self::assertFalse($c->doesntContain('1'));
        self::assertTrue($c->doesntContain(2));
        self::assertTrue($c->doesntContain('2'));

        $c = new Collection(vec['1']);
        self::assertFalse($c->doesntContain('1'));
        self::assertFalse($c->doesntContain(1));

        $c = new Collection(vec[null]);
        self::assertFalse($c->doesntContain(false));
        self::assertFalse($c->doesntContain(null));
        self::assertFalse($c->doesntContain(vec[]));
        self::assertFalse($c->doesntContain(0));
        self::assertFalse($c->doesntContain(''));

        $c = new Collection(vec[0]);
        self::assertFalse($c->doesntContain(0));
        self::assertFalse($c->doesntContain('0'));
        self::assertFalse($c->doesntContain(false));
        self::assertFalse($c->doesntContain(null));

        $c = new Collection(
            vec<mixed>['date', 'class', new CollectionTestFoo(50)],
        );

        self::assertFalse($c->doesntContain('date'));
        self::assertFalse($c->doesntContain('class'));
        self::assertTrue($c->doesntContain('foo'));
    }

    public function testDoesntContainStrict(): void {
        $c = new Collection(vec<arraykey>[1, 3, 5, '02']);

        self::assertFalse($c->doesntContainStrict(1));
        self::assertTrue($c->doesntContainStrict('1'));
        self::assertTrue($c->doesntContainStrict(2));
        self::assertFalse($c->doesntContainStrict('02'));
        self::assertTrue($c->doesntContainStrict('2'));
        self::assertTrue($c->doesntContainStrict(true));

        $c = new Collection(vec[0]);
        self::assertFalse($c->doesntContainStrict(0));
        self::assertTrue($c->doesntContainStrict('0'));

        self::assertTrue($c->doesntContainStrict(false));
        self::assertTrue($c->doesntContainStrict(null));

        $c = new Collection(vec[1, null]);
        self::assertFalse($c->doesntContainStrict(null));
        self::assertTrue($c->doesntContainStrict(0));
        self::assertTrue($c->doesntContainStrict(false));

        $c = new Collection(
            vec<mixed>['date', 'class', new CollectionTestFoo(50), ''],
        );

        self::assertFalse($c->doesntContainStrict('date'));
        self::assertFalse($c->doesntContainStrict('class'));
        self::assertTrue($c->doesntContainStrict('foo'));
        self::assertTrue($c->doesntContainStrict(null));
        self::assertFalse($c->doesntContainStrict(''));
    }

    public function testSome(): void {
        $c = new Collection(vec[1, 3, 5]);

        self::assertTrue($c->some(($value, $_) ==> $value < 5));
        self::assertFalse($c->some(($value, $_) ==> $value > 5));

        $c =
            new Collection(vec[dict['v' => 1], dict['v' => 3], dict['v' => 5]]);

        self::assertTrue($c->some(($x, $_) ==> $x['v'] === 1));
        self::assertFalse($c->some(($x, $_) ==> $x['v'] === 2));

        $c = new Collection(vec[
            dict['a' => false, 'b' => false],
            dict['a' => true, 'b' => false],
        ]);

        self::assertTrue($c->some(($x, $_) ==> $x['a']));
        self::assertFalse($c->some(($x, $_) ==> $x['b']));

        $c = new Collection(vec[null, 1, 2]);

        self::assertTrue($c->some(($value, $_) ==> $value is null));
    }

    public function testContainsStrict(): void {
        $c = new Collection(vec<arraykey>[1, 3, 5, '02']);

        self::assertTrue($c->containsStrict(1));
        self::assertFalse($c->containsStrict('1'));
        self::assertFalse($c->containsStrict(2));
        self::assertTrue($c->containsStrict('02'));
        self::assertFalse($c->containsStrict(true));

        $c = new Collection(vec[0]);
        self::assertTrue($c->containsStrict(0));
        self::assertFalse($c->containsStrict('0'));

        self::assertFalse($c->containsStrict(false));
        self::assertFalse($c->containsStrict(null));

        $c = new Collection(vec[1, null]);
        self::assertTrue($c->containsStrict(null));
        self::assertFalse($c->containsStrict(0));
        self::assertFalse($c->containsStrict(false));

        $c = new Collection(
            vec<mixed>['date', 'class', new CollectionTestFoo(50), ''],
        );

        self::assertTrue($c->containsStrict('date'));
        self::assertTrue($c->containsStrict('class'));
        self::assertFalse($c->containsStrict('foo'));
        self::assertFalse($c->containsStrict(null));
        self::assertTrue($c->containsStrict(''));
    }

    public function testGettingSumFromCollection(): void {
        $c = new Collection(
            vec[new CollectionTestFoo(50), new CollectionTestFoo(50)],
        );
        self::assertSame(100, $c->sum((CollectionTestFoo $i) ==> $i->foo));
    }

    public function testCanSumValuesWithoutACallback(): void {
        $c = new Collection(vec[1, 2, 3, 4, 5]);
        self::assertSame(15, $c->sum());
    }

    public function testGettingSumFromEmptyCollection(): void {
        $c = new Collection(vec<CollectionTestFoo>[]);
        self::assertSame(0, $c->sum((CollectionTestFoo $i) ==> $i->foo));
    }

    public function testValueRetrieverAcceptsDotNotation(): void {
        $c = new Collection(vec[
            shape('id' => 1, 'foo' => dict['bar' => 'B']),
            shape('id' => 2, 'foo' => dict['bar' => 'A']),
        ]);

        $c = $c->sortBy(($x, $_) ==> $x['foo']['bar']);
        self::assertSame(
            dict[0 => 2, 1 => 1],
            $c->pluck($x ==> $x['id'])->all(),
        );
    }

    public function testPullRetrievesItemFromCollection(): void {
        $c = new Collection(vec['foo', 'bar']);

        self::assertSame('foo', $c->pull(0));
        self::assertSame('bar', $c->pull(1));

        $c = new Collection(vec['foo', 'bar']);

        self::assertNull($c->pull(-1));
        self::assertNull($c->pull(2));
    }

    public function testPullRemovesItemFromCollection(): void {
        $c = new Collection(vec['foo', 'bar']);
        $c->pull(0);
        self::assertSame(dict[1 => 'bar'], $c->all());
        $c->pull(1);
        self::assertSame(dict[], $c->all());
    }

    public function testPullReturnsDefault(): void {
        $c = new Collection(vec<string>[]);
        $value = $c->pull(0, 'foo');
        self::assertSame('foo', $value);
    }

    public function testRejectWithoutAnArgumentRemovesTruthyValues(): void {
        $data1 = new Collection(vec[false, true, new Collection(), 0]);
        self::assertSame(dict[0 => false, 3 => 0], $data1->reject()->all());

        $data2 = new Collection(dict['a' => true, 'b' => true, 'c' => true]);
        self::assertTrue($data2->reject()->isEmpty());
    }

    public function testRejectRemovesElementsPassingTruthTest(): void {
        $c = new Collection(vec['foo', 'bar']);
        self::assertSame(
            dict[0 => 'foo'],
            $c->reject(($v, $_) ==> $v === 'bar')->values()->all(),
        );

        $c = new Collection(vec['foo', 'bar']);
        self::assertSame(
            dict[0 => 'foo', 1 => 'bar'],
            $c->reject(($v, $_) ==> $v === 'baz')->values()->all(),
        );

        $c = new Collection(dict<string, arraykey>[
            'id' => 1,
            'primary' => 'foo',
            'secondary' => 'bar',
        ]);
        self::assertSame(
            dict['primary' => 'foo', 'secondary' => 'bar'],
            $c->reject(($_, $key) ==> $key === 'id')->all(),
        );
    }

    public function testSearchReturnsIndexOfFirstFoundItem(): void {
        $c = new Collection(
            dict<arraykey, arraykey>[
                0 => 1,
                1 => 2,
                2 => 3,
                3 => 4,
                4 => 5,
                5 => 2,
                6 => 5,
                'foo' => 'bar',
            ],
        );

        self::assertSame(1, $c->search(2));
        self::assertSame(1, $c->search('2'));
        self::assertSame('foo', $c->search('bar'));
        self::assertSame(
            4,
            $c->searchUsing(($value, $_) ==> $value is int && $value > 4),
        );
        self::assertSame(
            'foo',
            $c->searchUsing(($value, $_) ==> !\is_numeric($value)),
        );
    }

    public function testSearchInStrictMode(): void {
        $c = new Collection(vec<mixed>[false, 0, 1, vec[], '']);
        self::assertNull($c->search('false', true));
        self::assertNull($c->search('1', true));
        self::assertSame(0, $c->search(false, true));
        self::assertSame(1, $c->search(0, true));
        self::assertSame(2, $c->search(1, true));
        self::assertSame(3, $c->search(vec[], true));
        self::assertSame(4, $c->search('', true));
    }

    public function testSearchReturnsFalseWhenItemIsNotFound(): void {
        $c = new Collection(
            dict<arraykey, arraykey>[
                0 => 1,
                1 => 2,
                2 => 3,
                3 => 4,
                4 => 5,
                'foo' => 'bar',
            ],
        );

        self::assertNull($c->search(6));
        self::assertNull($c->search('foo'));
        self::assertNull(
            $c->searchUsing(($value, $_) ==> $value is int && $value < 1),
        );
        self::assertNull($c->searchUsing(($value, $_) ==> $value === 'nope'));
    }

    public function testBeforeReturnsItemBeforeTheGivenItem(): void {
        $c = new Collection(dict<arraykey, arraykey>[
            0 => 1,
            1 => 2,
            2 => 3,
            3 => 4,
            4 => 5,
            5 => 2,
            6 => 5,
            'name' => 'taylor',
            'framework' => 'laravel',
        ]);

        self::assertSame(1, $c->before(2));
        self::assertSame(1, $c->before('2'));
        self::assertSame(5, $c->before('taylor'));
        self::assertSame('taylor', $c->before('laravel'));
    }

    public function testBeforeInStrictMode(): void {
        $c = new Collection(vec<mixed>[false, 0, 1, vec[], '']);
        self::assertNull($c->before('false', true));
        self::assertNull($c->before('1', true));
        self::assertNull($c->before(false, true));
        self::assertSame(false, $c->before(0, true));
        self::assertSame(0, $c->before(1, true));
        self::assertSame(1, $c->before(vec[], true));
        self::assertSame(vec[], $c->before('', true));
    }

    public function testBeforeReturnsNullWhenItemIsNotFound(): void {
        $c = new Collection(
            dict<arraykey, arraykey>[
                0 => 1,
                1 => 2,
                2 => 3,
                3 => 4,
                4 => 5,
                'foo' => 'bar',
            ],
        );

        self::assertNull($c->before(6));
        self::assertNull($c->before('foo'));
    }

    public function testBeforeReturnsNullWhenItemOnTheFirstitem(): void {
        $c = new Collection(
            dict<arraykey, arraykey>[
                0 => 1,
                1 => 2,
                2 => 3,
                3 => 4,
                4 => 5,
                'foo' => 'bar',
            ],
        );

        self::assertNull($c->before(1));

        $c = new Collection(
            dict<arraykey, arraykey>[
                'foo' => 'bar',
                0 => 1,
                1 => 2,
                2 => 3,
                3 => 4,
                4 => 5,
            ],
        );
        self::assertNull($c->before('bar'));
    }

    public function testAfterReturnsItemAfterTheGivenItem(): void {
        $c = new Collection(dict<arraykey, arraykey>[
            0 => 1,
            1 => 2,
            2 => 3,
            3 => 4,
            4 => 2,
            5 => 5,
            'name' => 'taylor',
            'framework' => 'laravel',
        ]);

        self::assertSame(2, $c->after(1));
        self::assertSame(3, $c->after(2));
        self::assertSame(4, $c->after(3));
        self::assertSame(2, $c->after(4));
        self::assertSame('taylor', $c->after(5));
        self::assertSame('laravel', $c->after('taylor'));
    }

    public function testAfterInStrictMode(): void {
        $c = new Collection(vec<mixed>[false, 0, 1, vec[], '']);

        self::assertNull($c->after('false', true));
        self::assertNull($c->after('1', true));
        self::assertNull($c->after('', true));
        self::assertSame(0, $c->after(false, true));
        self::assertSame(vec[], $c->after(1, true));
        self::assertSame('', $c->after(vec[], true));
    }

    public function testAfterReturnsNullWhenItemIsNotFound(): void {
        $c = new Collection(
            dict<arraykey, arraykey>[
                0 => 1,
                1 => 2,
                2 => 3,
                3 => 4,
                4 => 5,
                'foo' => 'bar',
            ],
        );

        self::assertNull($c->after(6));
        self::assertNull($c->after('foo'));
    }

    public function testAfterReturnsNullWhenItemOnTheLastItem(): void {
        $c = new Collection(
            dict<arraykey, arraykey>[
                0 => 1,
                1 => 2,
                2 => 3,
                3 => 4,
                4 => 5,
                'foo' => 'bar',
            ],
        );

        self::assertNull($c->after('bar'));

        $c = new Collection(
            dict<arraykey, arraykey>[
                'foo' => 'bar',
                0 => 1,
                1 => 2,
                2 => 3,
                3 => 4,
                4 => 5,
            ],
        );
        self::assertNull($c->after(5));
    }

    public function testKeys(): void {
        $c = new Collection(dict['name' => 'taylor', 'framework' => 'laravel']);
        self::assertSame(
            dict[0 => 'name', 1 => 'framework'],
            $c->keys()->all(),
        );

        $c = new Collection(vec['taylor', 'laravel']);
        self::assertSame(dict[0 => 0, 1 => 1], $c->keys()->all());
    }

    public function testPaginate(): void {
        $c = new Collection(vec['one', 'two', 'three', 'four']);
        self::assertSame(
            dict[0 => 'one', 1 => 'two'],
            $c->forPage(0, 2)->all(),
        );
        self::assertSame(
            dict[0 => 'one', 1 => 'two'],
            $c->forPage(1, 2)->all(),
        );
        self::assertSame(
            dict[2 => 'three', 3 => 'four'],
            $c->forPage(2, 2)->all(),
        );
        self::assertSame(dict[], $c->forPage(3, 2)->all());
    }

    public function testPrepend(): void {
        $c = new Collection(vec['one', 'two', 'three', 'four']);
        self::assertSame(
            dict(vec['zero', 'one', 'two', 'three', 'four']),
            $c->prepend('zero')->all(),
        );

        $c = new Collection(dict<arraykey, int>['one' => 1, 'two' => 2]);
        self::assertSame(
            dict['zero' => 0, 'one' => 1, 'two' => 2],
            $c->prepend(0, 'zero')->all(),
        );

        $c = new Collection(dict<arraykey, int>['one' => 1, 'two' => 2]);
        self::assertSame(
            dict['' => 0, 'one' => 1, 'two' => 2],
            $c->prepend(0, '')->all(),
        );
    }

    public function testPushWithOneItem(): void {
        $expected = dict[
            0 => 4,
            1 => 5,
            2 => 6,
            3 => vec['a', 'b', 'c'],
            4 => dict[
                'who' => 'Jonny',
                'preposition' => 'from',
                'where' => 'Laroe',
            ],
            5 => 'Jonny from Laroe',
        ];

        $data = new Collection(vec<mixed>[4, 5, 6]);
        $data->push(vec['a', 'b', 'c']);
        $data->push(
            dict['who' => 'Jonny', 'preposition' => 'from', 'where' => 'Laroe'],
        );
        $actual = $data->push('Jonny from Laroe')->toArray();

        self::assertSame($expected, $actual);
    }

    public function testPushWithMultipleItems(): void {
        $expected = dict[
            0 => 4,
            1 => 5,
            2 => 6,
            3 => 'Jonny',
            4 => 'from',
            5 => 'Laroe',
            6 => 'Jonny',
            7 => 'from',
            8 => 'Laroe',
            9 => 'a',
            10 => 'b',
            11 => 'c',
        ];

        $data = new Collection(vec<arraykey>[4, 5, 6]);
        $data->push('Jonny', 'from', 'Laroe');
        $data->push(...vec(dict[11 => 'Jonny', 12 => 'from', 13 => 'Laroe']));
        $data->push(...vec(Collection::make(vec['a', 'b', 'c'])));
        $actual = $data->push()->toArray();

        self::assertSame($expected, $actual);
    }

    public function testUnshiftWithOneItem(): void {
        $expected = dict[
            0 => 'Jonny from Laroe',
            1 => dict[
                'who' => 'Jonny',
                'preposition' => 'from',
                'where' => 'Laroe',
            ],
            2 => vec['a', 'b', 'c'],
            3 => 4,
            4 => 5,
            5 => 6,
        ];

        $data = new Collection(vec<mixed>[4, 5, 6]);
        $data->unshift(vec['a', 'b', 'c']);
        $data->unshift(
            dict['who' => 'Jonny', 'preposition' => 'from', 'where' => 'Laroe'],
        );
        $actual = $data->unshift('Jonny from Laroe')->toArray();

        self::assertSame($expected, $actual);
    }

    public function testUnshiftWithMultipleItems(): void {
        $expected = dict[
            0 => 'a',
            1 => 'b',
            2 => 'c',
            3 => 'Jonny',
            4 => 'from',
            5 => 'Laroe',
            6 => 'Jonny',
            7 => 'from',
            8 => 'Laroe',
            9 => 4,
            10 => 5,
            11 => 6,
        ];

        $data = new Collection(vec<arraykey>[4, 5, 6]);
        $data->unshift('Jonny', 'from', 'Laroe');
        $data->unshift(
            ...vec(dict[11 => 'Jonny', 12 => 'from', 13 => 'Laroe'])
        );
        $data->unshift(...vec(Collection::make(vec['a', 'b', 'c'])));
        $actual = $data->unshift()->toArray();

        self::assertSame($expected, $actual);
    }

    public function testZip(): void {
        $c = new Collection(vec[1, 2, 3]);
        $c = $c->zip(new Collection(vec[4, 5, 6]));
        self::assertInstanceOf(Collection::class, $c);
        self::assertCount(3, $c);
        self::assertSame(vec[1, 4], $c->get(0));
        self::assertSame(vec[2, 5], $c->get(1));
        self::assertSame(vec[3, 6], $c->get(2));

        $c = new Collection(vec[1, 2, 3]);
        $c = $c->zip(vec[4, 5, 6], vec[7, 8, 9]);
        self::assertCount(3, $c);
        self::assertSame(vec[1, 4, 7], $c->get(0));
        self::assertSame(vec[2, 5, 8], $c->get(1));
        self::assertSame(vec[3, 6, 9], $c->get(2));

        $c = new Collection(vec[1, 2, 3]);
        $c = $c->zip(vec[4, 5, 6], vec[7]);
        self::assertCount(3, $c);
        self::assertSame(vec[1, 4, 7], $c->get(0));
        self::assertSame(vec[2, 5, null], $c->get(1));
        self::assertSame(vec[3, 6, null], $c->get(2));
    }

    public function testPadPadsArrayWithValue(): void {
        $c = new Collection(vec[1, 2, 3]);
        $c = $c->pad(4, 0);
        self::assertSame(dict(vec[1, 2, 3, 0]), $c->all());

        $c = new Collection(vec[1, 2, 3, 4, 5]);
        $c = $c->pad(4, 0);
        self::assertSame(dict(vec[1, 2, 3, 4, 5]), $c->all());

        $c = new Collection(vec[1, 2, 3]);
        $c = $c->pad(-4, 0);
        self::assertSame(dict(vec[0, 1, 2, 3]), $c->all());

        $c = new Collection(vec[1, 2, 3, 4, 5]);
        $c = $c->pad(-4, 0);
        self::assertSame(dict(vec[1, 2, 3, 4, 5]), $c->all());
    }

    public function testGettingMaxItemsFromCollection(): void {
        $c = new Collection(
            vec[new CollectionTestFoo(10), new CollectionTestFoo(20)],
        );
        self::assertSame(20, $c->max((CollectionTestFoo $item) ==> $item->foo));

        $c = new Collection(vec[dict['foo' => 10], dict['foo' => 20]]);
        self::assertSame(20, $c->max($item ==> $item['foo']));

        $c = new Collection(vec[1, 2, 3, 4, 5]);
        self::assertSame(5, $c->max());

        $c = new Collection(vec<int>[]);
        self::assertNull($c->max());
    }

    public function testGettingMinItemsFromCollection(): void {
        $c = new Collection(
            vec[new CollectionTestFoo(10), new CollectionTestFoo(20)],
        );
        self::assertSame(10, $c->min((CollectionTestFoo $item) ==> $item->foo));

        $c = new Collection(vec[dict['foo' => 10], dict['foo' => 20]]);
        self::assertSame(10, $c->min($item ==> $item['foo']));

        $c = new Collection(
            vec<dict<string, ?int>>[
                dict['foo' => 10],
                dict['foo' => 20],
                dict['foo' => null],
            ],
        );
        self::assertSame(10, $c->min($item ==> $item['foo']));

        $c = new Collection(vec[1, 2, 3, 4, 5]);
        self::assertSame(1, $c->min());

        $c = new Collection(vec[1, null, 3, 4, 5]);
        self::assertSame(1, $c->min());

        $c = new Collection(vec[0, 1, 2, 3, 4]);
        self::assertSame(0, $c->min());

        $c = new Collection(vec<int>[]);
        self::assertNull($c->min());
    }

    public function testOnly(): void {
        $data = new Collection(dict[
            'first' => 'Taylor',
            'last' => 'Otwell',
            'email' => 'taylorotwell@gmail.com',
        ]);

        self::assertSame(
            dict['first' => 'Taylor'],
            $data->only(vec['first', 'missing'])->all(),
        );
        self::assertSame(
            dict['first' => 'Taylor'],
            $data->only(Collection::make(vec['first', 'missing']))->all(),
        );

        self::assertSame(
            dict['first' => 'Taylor', 'email' => 'taylorotwell@gmail.com'],
            $data->only(vec['first', 'email'])->all(),
        );
        self::assertSame(
            dict['first' => 'Taylor', 'email' => 'taylorotwell@gmail.com'],
            $data->only(Collection::make(vec['first', 'email']))->all(),
        );
    }

    public function testSelectWithArrays(): void {
        $data = new Collection(vec[
            dict[
                'first' => 'Taylor',
                'last' => 'Otwell',
                'email' => 'taylorotwell@gmail.com',
            ],
            dict[
                'first' => 'Jess',
                'last' => 'Archer',
                'email' => 'jessarcher@gmail.com',
            ],
        ]);

        self::assertSame(
            dict[0 => dict['first' => 'Taylor'], 1 => dict['first' => 'Jess']],
            $data->select(vec['first', 'missing'])->all(),
        );
        self::assertSame(
            dict[0 => dict['first' => 'Taylor'], 1 => dict['first' => 'Jess']],
            $data->select(Collection::make(vec['first', 'missing']))->all(),
        );

        self::assertSame(
            dict[
                0 => dict[
                    'first' => 'Taylor',
                    'email' => 'taylorotwell@gmail.com',
                ],
                1 => dict['first' => 'Jess', 'email' => 'jessarcher@gmail.com'],
            ],
            $data->select(vec['first', 'email'])->all(),
        );

        self::assertSame(
            dict[
                0 => dict[
                    'first' => 'Taylor',
                    'email' => 'taylorotwell@gmail.com',
                ],
                1 => dict['first' => 'Jess', 'email' => 'jessarcher@gmail.com'],
            ],
            $data->select(Collection::make(vec['first', 'email']))->all(),
        );
    }

    public function testSelectPreservesKeys(): void {
        $data = new Collection(vec<dict<string, arraykey>>[
            dict['id' => 10, 'name' => 'Taylor'],
            dict['id' => 20, 'name' => 'Jess'],
        ]);

        self::assertSame(
            dict[
                10 => dict['name' => 'Taylor'],
                20 => dict['name' => 'Jess'],
            ],
            $data->keyBy(($x, $_) ==> $x['id'])->select(vec['name'])->all(),
        );

        self::assertSame(
            dict[1 => dict['name' => 'Jess']],
            $data->filter(($item, $_) ==> $item['id'] === 20)
                ->select(vec['name'])
                ->all(),
        );
    }

    public function testGettingAvgItemsFromCollection(): void {
        $c = new Collection(
            vec[new CollectionTestFoo(10), new CollectionTestFoo(20)],
        );
        self::assertEquals(
            15,
            $c->avg((CollectionTestFoo $item) ==> $item->foo),
        );

        $c = new Collection(
            vec<dict<string, ?int>>[
                dict['foo' => 10],
                dict['foo' => 20],
                dict['foo' => null],
            ],
        );
        self::assertEquals(15, $c->avg($item ==> $item['foo']));

        $c = new Collection(vec[dict['foo' => 10], dict['foo' => 20]]);
        self::assertEquals(15, $c->avg($item ==> $item['foo']));

        $c = new Collection(vec[1, 2, 3, 4, 5]);
        self::assertEquals(3, $c->avg());

        $c = new Collection(vec<int>[]);
        self::assertNull($c->avg());

        $c = new Collection(vec[dict['foo' => '4'], dict['foo' => '2']]);
        self::assertEquals(
            3,
            $c->avg(
                $item ==>
                    \is_numeric($item['foo']) ? (float)$item['foo'] : null,
            ),
        );

        $c = new Collection(vec[dict['foo' => 1], dict['foo' => 2]]);
        self::assertSame(1.5, $c->avg($item ==> $item['foo']));

        $c = new Collection(vec[0]);
        self::assertEquals(0, $c->avg());
    }

    public function testJsonSerialize(): void {
        $c = new Collection(vec<mixed>[
            new CollectionTestArrayable(dict['foo' => 'bar']),
            new CollectionTestJsonable(),
            new CollectionTestJsonSerializeObject(),
            new CollectionTestJsonSerializeToString(),
            'baz',
        ]);

        self::assertSame(
            vec[
                dict['foo' => 'bar'],
                dict['foo' => 'bar'],
                dict['foo' => 'bar'],
                'foobar',
                'baz',
            ],
            $c->jsonSerialize(),
        );
    }

    public function testCombineWithArray(): void {
        $c = new Collection(vec[1, 2, 3]);
        $actual = $c->combine(vec[4, 5, 6])->toArray();
        $expected = dict[
            1 => 4,
            2 => 5,
            3 => 6,
        ];

        self::assertSame($expected, $actual);

        $c = new Collection(vec['name', 'family']);
        $actual = $c->combine(dict[1 => 'taylor', 2 => 'otwell'])->toArray();
        $expected = dict[
            'name' => 'taylor',
            'family' => 'otwell',
        ];

        self::assertSame($expected, $actual);

        $c = new Collection(dict[1 => 'name', 2 => 'family']);
        $actual = $c->combine(vec['taylor', 'otwell'])->toArray();

        self::assertSame($expected, $actual);

        $c = new Collection(dict[1 => 'name', 2 => 'family']);
        $actual = $c->combine(dict[2 => 'taylor', 3 => 'otwell'])->toArray();

        self::assertSame($expected, $actual);
    }

    public function testCombineWithCollection(): void {
        $expected = dict[
            1 => 4,
            2 => 5,
            3 => 6,
        ];

        $keyCollection = new Collection(Vec\keys($expected));
        $valueCollection = new Collection(vec($expected));
        $actual = $keyCollection->combine($valueCollection)->toArray();

        self::assertSame($expected, $actual);
    }

    public function testCombineWithFewerValuesThanKeysThrows(): void {
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> (new Collection(vec[1, 2]))->combine(vec[3])->all(),
        );
    }

    public function testCombineWithMoreValuesThanKeysThrows(): void {
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> (new Collection(vec[1]))->combine(vec[2, 3])->all(),
        );
    }

    public function testConcatWithArray(): void {
        $expected = dict[
            0 => 4,
            1 => 5,
            2 => 6,
            3 => 'a',
            4 => 'b',
            5 => 'c',
            6 => 'Jonny',
            7 => 'from',
            8 => 'Laroe',
            9 => 'Jonny',
            10 => 'from',
            11 => 'Laroe',
        ];

        $data = new Collection(vec<arraykey>[4, 5, 6]);
        $data = $data->concat(vec['a', 'b', 'c']);
        $data = $data->concat(
            dict['who' => 'Jonny', 'preposition' => 'from', 'where' => 'Laroe'],
        );
        $actual = $data->concat(
            dict['who' => 'Jonny', 'preposition' => 'from', 'where' => 'Laroe'],
        )
            ->toArray();

        self::assertSame($expected, $actual);
    }

    public function testConcatWithCollection(): void {
        $expected = dict[
            0 => 4,
            1 => 5,
            2 => 6,
            3 => 'a',
            4 => 'b',
            5 => 'c',
            6 => 'Jonny',
            7 => 'from',
            8 => 'Laroe',
            9 => 'Jonny',
            10 => 'from',
            11 => 'Laroe',
        ];

        $firstCollection = new Collection(vec<arraykey>[4, 5, 6]);
        $secondCollection = new Collection(vec<arraykey>['a', 'b', 'c']);
        $thirdCollection = new Collection(
            dict<string, arraykey>[
                'who' => 'Jonny',
                'preposition' => 'from',
                'where' => 'Laroe',
            ],
        );
        $result = $firstCollection->concat($secondCollection);
        $result = $result->concat($thirdCollection);
        $actual = $result->concat($thirdCollection)->toArray();

        self::assertSame($expected, $actual);
    }

    public function testReduce(): void {
        $data = new Collection(vec[1, 2, 3]);
        self::assertSame(
            6,
            $data->reduce(($carry, $element, $_) ==> $carry + $element, 0),
        );

        $data = new Collection(dict[
            'foo' => 'bar',
            'baz' => 'qux',
        ]);
        self::assertSame(
            'foobarbazqux',
            $data->reduce(
                ($carry, $element, $key) ==> $carry.$key.$element,
                '',
            ),
        );
    }

    public function testReduceInto(): void {
        $data = new Collection(vec[1, 2, 3]);
        self::assertSame(
            6,
            $data->reduceInto(
                new Ref(0),
                ($result, $element, $_) ==> {
                    $result->value += $element;
                },
            )
                ->value,
        );

        $data = new Collection(dict[
            'foo' => 'bar',
            'baz' => 'qux',
        ]);
        self::assertSame(
            'foobarbazqux',
            $data->reduceInto(
                new Ref<string>(''),
                ($result, $element, $key) ==> {
                    $result->value .= $key.$element;
                },
            )
                ->value,
        );

        $data = new Collection(vec[1, 2, 3, 4, 5]);
        $result = $data->reduceInto(
            new Ref(vec[]),
            ($result, $value, $_) ==> {
                if ($value % 2 === 0) {
                    $result->value[] = $value;
                }
            },
        );
        self::assertSame(vec[2, 4], $result->value);
    }

    public function testReduceSpread(): void {
        $data = new Collection(vec[-1, 0, 1, 2, 3, 4, 5]);

        list($sum, $max, $min) = $data->reduceSpread(
            (mixed ...$args) ==> {
                $sum = $args[0] as int;
                $max = $args[1] as int;
                $min = $args[2] as int;
                $value = $args[3] as int;
                $sum += $value;
                $max = Math\maxva($max, $value);
                $min = Math\minva($min, $value);

                return vec[$sum, $max, $min];
            },
            0,
            \PHP_INT_MIN,
            \PHP_INT_MAX,
        );

        self::assertSame(14, $sum);
        self::assertSame(5, $max);
        self::assertSame(-1, $min);
    }

    public function testPipe(): void {
        $data = new Collection(vec[1, 2, 3]);

        self::assertSame(6, $data->pipe($data ==> $data->sum()));
    }

    public function testPipeInto(): void {
        $data = new Collection(vec['first', 'second']);

        $instance = $data->pipeInto($c ==> new CollectionTestMapIntoObject($c));

        self::assertSame($data, $instance->value);
    }

    public function testPipeThrough(): void {
        $data = new Collection(vec[1, 2, 3]);

        $result = $data->pipeThrough(vec[
            (mixed $data) ==> new Collection(
                Vec\concat(
                    vec(($data as Collection<_, _>)->all()),
                    vec<mixed>[4, 5],
                ),
            ),
            (mixed $data) ==> ($data as Collection<_, _>)->sum(),
        ]);

        self::assertSame(15, $result);
    }

    public function testMedianValueWithArrayCollection(): void {
        $data = new Collection(vec[1, 2, 2, 4]);

        self::assertEquals(2, $data->median());
    }

    public function testMedianValueByKey(): void {
        $data = new Collection(vec[
            new CollectionTestFoo(1),
            new CollectionTestFoo(2),
            new CollectionTestFoo(2),
            new CollectionTestFoo(4),
        ]);
        self::assertEquals(
            2,
            $data->median((CollectionTestFoo $x) ==> $x->foo),
        );
    }

    public function testMedianOnCollectionWithNull(): void {
        $data = new Collection(vec<dict<string, ?int>>[
            dict['foo' => 1],
            dict['foo' => 2],
            dict['foo' => 4],
            dict['foo' => null],
        ]);
        self::assertEquals(2, $data->median($x ==> $x['foo']));
    }

    public function testEvenMedianCollection(): void {
        $data = new Collection(
            vec[new CollectionTestFoo(0), new CollectionTestFoo(3)],
        );
        self::assertSame(
            1.5,
            $data->median((CollectionTestFoo $x) ==> $x->foo),
        );
    }

    public function testMedianOutOfOrderCollection(): void {
        $data = new Collection(vec[
            new CollectionTestFoo(0),
            new CollectionTestFoo(5),
            new CollectionTestFoo(3),
        ]);
        self::assertEquals(
            3,
            $data->median((CollectionTestFoo $x) ==> $x->foo),
        );
    }

    public function testMedianOnEmptyCollectionReturnsNull(): void {
        $data = new Collection(vec<int>[]);
        self::assertNull($data->median());
    }

    public function testModeOnNullCollection(): void {
        $data = new Collection(vec<int>[]);
        self::assertNull($data->mode());
    }

    public function testMode(): void {
        $data = new Collection(vec[1, 2, 3, 4, 4, 5]);
        self::assertIsArray($data->mode());
        self::assertSame(vec[4], $data->mode());
    }

    public function testModeValueByKey(): void {
        $data = new Collection(vec[
            new CollectionTestFoo(1),
            new CollectionTestFoo(1),
            new CollectionTestFoo(2),
            new CollectionTestFoo(4),
        ]);
        $data2 = new Collection(vec[
            dict['foo' => 1],
            dict['foo' => 1],
            dict['foo' => 2],
            dict['foo' => 4],
        ]);
        self::assertSame(
            vec[1],
            $data->mode((CollectionTestFoo $x) ==> $x->foo),
        );
        self::assertSame(
            $data2->mode($x ==> $x['foo']),
            $data->mode((CollectionTestFoo $x) ==> $x->foo),
        );
    }

    public function testWithMultipleModeValues(): void {
        $data = new Collection(vec[1, 2, 2, 1]);
        self::assertSame(vec[1, 2], $data->mode());
    }

    public function testModeOnCollectionWithNull(): void {
        $data = new Collection(vec<dict<string, ?int>>[
            dict['foo' => 5],
            dict['foo' => null],
            dict['foo' => null],
        ]);
        self::assertSame(vec[5], $data->mode($x ==> $x['foo']));

        $data = new Collection(vec[null, 3]);
        self::assertSame(vec[3], $data->mode());
    }

    public function testModeOnCollectionWithOnlyNullsReturnsNull(): void {
        $data = new Collection(vec[null, null]);
        self::assertNull($data->mode());
    }

    public function testSliceOffset(): void {
        $data = new Collection(vec[1, 2, 3, 4, 5, 6, 7, 8]);
        self::assertSame(
            dict(vec[4, 5, 6, 7, 8]),
            $data->slice(3)->values()->toArray(),
        );
    }

    public function testSliceNegativeOffset(): void {
        $data = new Collection(vec[1, 2, 3, 4, 5, 6, 7, 8]);
        self::assertSame(
            dict(vec[6, 7, 8]),
            $data->slice(-3)->values()->toArray(),
        );
    }

    public function testSliceOffsetAndLength(): void {
        $data = new Collection(vec[1, 2, 3, 4, 5, 6, 7, 8]);
        self::assertSame(
            dict(vec[4, 5, 6]),
            $data->slice(3, 3)->values()->toArray(),
        );
    }

    public function testSliceOffsetAndNegativeLength(): void {
        $data = new Collection(vec[1, 2, 3, 4, 5, 6, 7, 8]);
        self::assertSame(
            dict(vec[4, 5, 6, 7]),
            $data->slice(3, -1)->values()->toArray(),
        );
    }

    public function testSliceNegativeOffsetAndLength(): void {
        $data = new Collection(vec[1, 2, 3, 4, 5, 6, 7, 8]);
        self::assertSame(
            dict(vec[4, 5, 6]),
            $data->slice(-5, 3)->values()->toArray(),
        );
    }

    public function testSliceNegativeOffsetAndNegativeLength(): void {
        $data = new Collection(vec[1, 2, 3, 4, 5, 6, 7, 8]);
        self::assertSame(
            dict(vec[3, 4, 5, 6]),
            $data->slice(-6, -2)->values()->toArray(),
        );
    }

    public function testSplitCollectionWithADivisibleCount(): void {
        $data = new Collection(vec['a', 'b', 'c', 'd']);
        $split = $data->split(2);

        self::assertSame(dict(vec['a', 'b']), $split->get(0)?->all());
        self::assertSame(dict(vec['c', 'd']), $split->get(1)?->all());
        self::assertInstanceOf(Collection::class, $split);

        self::assertSame(
            dict[0 => dict(vec['a', 'b']), 1 => dict(vec['c', 'd'])],
            $data->split(2)
                ->map(($chunk, $_) ==> $chunk->values()->toArray())
                ->toArray(),
        );

        $data = new Collection(vec[1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
        $split = $data->split(2);

        self::assertSame(dict(vec[1, 2, 3, 4, 5]), $split->get(0)?->all());
        self::assertSame(dict(vec[6, 7, 8, 9, 10]), $split->get(1)?->all());

        self::assertSame(
            dict[0 => dict(vec[1, 2, 3, 4, 5]), 1 => dict(vec[6, 7, 8, 9, 10])],
            $data->split(2)
                ->map(($chunk, $_) ==> $chunk->values()->toArray())
                ->toArray(),
        );
    }

    public function testSplitCollectionWithAnUndivisableCount(): void {
        $data = new Collection(vec['a', 'b', 'c']);
        $split = $data->split(2);

        self::assertSame(dict(vec['a', 'b']), $split->get(0)?->all());
        self::assertSame(dict(vec['c']), $split->get(1)?->all());

        self::assertSame(
            dict[0 => dict(vec['a', 'b']), 1 => dict(vec['c'])],
            $data->split(2)
                ->map(($chunk, $_) ==> $chunk->values()->toArray())
                ->toArray(),
        );
    }

    public function testSplitCollectionWithCountLessThenDivisor(): void {
        $data = new Collection(vec['a']);
        $split = $data->split(2);

        self::assertSame(dict(vec['a']), $split->get(0)?->all());
        self::assertNull($split->get(1));

        self::assertSame(
            dict[0 => dict(vec['a'])],
            $data->split(2)
                ->map(($chunk, $_) ==> $chunk->values()->toArray())
                ->toArray(),
        );
    }

    public function testSplitCollectionIntoThreeWithCountOfFour(): void {
        $data = new Collection(vec['a', 'b', 'c', 'd']);
        $split = $data->split(3);

        self::assertSame(dict(vec['a', 'b']), $split->get(0)?->all());
        self::assertSame(dict(vec['c']), $split->get(1)?->all());
        self::assertSame(dict(vec['d']), $split->get(2)?->all());

        self::assertSame(
            dict[
                0 => dict(vec['a', 'b']),
                1 => dict(vec['c']),
                2 => dict(vec['d']),
            ],
            $data->split(3)
                ->map(($chunk, $_) ==> $chunk->values()->toArray())
                ->toArray(),
        );
    }

    public function testSplitCollectionIntoThreeWithCountOfFive(): void {
        $data = new Collection(vec['a', 'b', 'c', 'd', 'e']);
        $split = $data->split(3);

        self::assertSame(dict(vec['a', 'b']), $split->get(0)?->all());
        self::assertSame(dict(vec['c', 'd']), $split->get(1)?->all());
        self::assertSame(dict(vec['e']), $split->get(2)?->all());

        self::assertSame(
            dict[
                0 => dict(vec['a', 'b']),
                1 => dict(vec['c', 'd']),
                2 => dict(vec['e']),
            ],
            $data->split(3)
                ->map(($chunk, $_) ==> $chunk->values()->toArray())
                ->toArray(),
        );
    }

    public function testSplitCollectionIntoSixWithCountOfTen(): void {
        $data = new Collection(
            vec['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j'],
        );
        $split = $data->split(6);

        self::assertSame(dict(vec['a', 'b']), $split->get(0)?->all());
        self::assertSame(dict(vec['c', 'd']), $split->get(1)?->all());
        self::assertSame(dict(vec['e', 'f']), $split->get(2)?->all());
        self::assertSame(dict(vec['g', 'h']), $split->get(3)?->all());
        self::assertSame(dict(vec['i']), $split->get(4)?->all());
        self::assertSame(dict(vec['j']), $split->get(5)?->all());

        self::assertSame(
            dict[
                0 => dict(vec['a', 'b']),
                1 => dict(vec['c', 'd']),
                2 => dict(vec['e', 'f']),
                3 => dict(vec['g', 'h']),
                4 => dict(vec['i']),
                5 => dict(vec['j']),
            ],
            $data->split(6)
                ->map(($chunk, $_) ==> $chunk->values()->toArray())
                ->toArray(),
        );
    }

    public function testSplitEmptyCollection(): void {
        $data = new Collection(vec<string>[]);
        $split = $data->split(2);

        self::assertNull($split->get(0));
        self::assertNull($split->get(1));

        self::assertSame(
            dict[],
            $data->split(2)
                ->map(($chunk, $_) ==> $chunk->values()->toArray())
                ->toArray(),
        );
    }

    public function testPartition(): void {
        $data = new Collection(Vec\range(1, 10));

        list($firstPartition, $secondPartition) =
            vec($data->partition(($i, $_) ==> $i <= 5)->all());

        self::assertSame(
            dict(vec[1, 2, 3, 4, 5]),
            $firstPartition->values()->toArray(),
        );
        self::assertSame(
            dict(vec[6, 7, 8, 9, 10]),
            $secondPartition->values()->toArray(),
        );
    }

    public function testPartitionCallbackWithKey(): void {
        $data = new Collection(vec['zero', 'one', 'two', 'three']);

        list($even, $odd) =
            vec($data->partition(($_, $index) ==> $index % 2 === 0)->all());

        self::assertSame(dict(vec['zero', 'two']), $even->values()->toArray());
        self::assertSame(dict(vec['one', 'three']), $odd->values()->toArray());
    }

    public function testPartitionByKey(): void {
        $courses = new Collection(vec[
            shape('free' => true, 'title' => 'Basic'),
            shape('free' => false, 'title' => 'Premium'),
        ]);

        list($free, $premium) =
            vec($courses->partition(($x, $_) ==> $x['free'])->all());

        self::assertSame(
            dict[0 => shape('free' => true, 'title' => 'Basic')],
            $free->values()->toArray(),
        );
        self::assertSame(
            dict[0 => shape('free' => false, 'title' => 'Premium')],
            $premium->values()->toArray(),
        );
    }

    public function testPartitionWithOperators(): void {
        $data = new Collection(vec[
            shape('name' => 'Tim', 'age' => 17),
            shape('name' => 'Agatha', 'age' => 62),
            shape('name' => 'Kristina', 'age' => 33),
            shape('name' => 'Tim', 'age' => 41),
        ]);

        list($tims, $others) =
            vec($data->partition(($x, $_) ==> $x['name'] === 'Tim')->all());

        self::assertSame(
            dict[
                0 => shape('name' => 'Tim', 'age' => 17),
                1 => shape('name' => 'Tim', 'age' => 41),
            ],
            $tims->values()->all(),
        );

        self::assertSame(
            dict[
                0 => shape('name' => 'Agatha', 'age' => 62),
                1 => shape('name' => 'Kristina', 'age' => 33),
            ],
            $others->values()->all(),
        );

        list($adults, $minors) =
            vec($data->partition(($x, $_) ==> $x['age'] >= 18)->all());

        self::assertSame(
            dict[
                0 => shape('name' => 'Agatha', 'age' => 62),
                1 => shape('name' => 'Kristina', 'age' => 33),
                2 => shape('name' => 'Tim', 'age' => 41),
            ],
            $adults->values()->all(),
        );

        self::assertSame(
            dict[0 => shape('name' => 'Tim', 'age' => 17)],
            $minors->values()->all(),
        );
    }

    public function testPartitionPreservesKeys(): void {
        $courses = new Collection(dict[
            'a' => shape('free' => true),
            'b' => shape('free' => false),
            'c' => shape('free' => true),
        ]);

        list($free, $premium) =
            vec($courses->partition(($x, $_) ==> $x['free'])->all());

        self::assertSame(
            dict['a' => shape('free' => true), 'c' => shape('free' => true)],
            $free->toArray(),
        );
        self::assertSame(
            dict['b' => shape('free' => false)],
            $premium->toArray(),
        );
    }

    public function testPartitionEmptyCollection(): void {
        $data = new Collection(vec<int>[]);

        self::assertCount(2, $data->partition(($_, $_) ==> true));
    }

    public function testTap(): void {
        $data = new Collection(vec[1, 2, 3]);

        $fromTap = new Ref(dict[]);
        $tappedInstance = new Ref(null);
        $data = $data->tap($data ==> {
            $fromTap->value = $data->slice(0, 1)->toArray();
            $tappedInstance->value = $data;
        });

        self::assertSame($data, $tappedInstance->value);
        self::assertSame(dict[0 => 1], $fromTap->value);
        self::assertSame(dict(vec[1, 2, 3]), $data->toArray());
    }

    public function testWhen(): void {
        $data = new Collection(vec['michael', 'tom']);

        $data = $data->when(
            'adam',
            ($data, $newName) ==> $data->push($newName as string),
        );

        self::assertSame(dict(vec['michael', 'tom', 'adam']), $data->toArray());

        $data = new Collection(vec['michael', 'tom']);

        $data = $data->when(false, ($data, $_) ==> $data->push('adam'));

        self::assertSame(dict(vec['michael', 'tom']), $data->toArray());
    }

    public function testWhenDefault(): void {
        $data = new Collection(vec['michael', 'tom']);

        $data = $data->when(
            false,
            ($data, $_) ==> $data->push('adam'),
            ($data, $_) ==> $data->push('taylor'),
        );

        self::assertSame(
            dict(vec['michael', 'tom', 'taylor']),
            $data->toArray(),
        );
    }

    public function testWhenEmpty(): void {
        $data = new Collection(vec['michael', 'tom']);

        $data = $data->whenEmpty($_ ==> {
            throw new \Exception(
                'whenEmpty() should not trigger on a collection with items',
            );
        });

        self::assertSame(dict(vec['michael', 'tom']), $data->toArray());

        $data = new Collection(vec<string>[]);

        $data = $data->whenEmpty($data ==> $data->push('adam'));

        self::assertSame(dict(vec['adam']), $data->toArray());
    }

    public function testWhenEmptyDefault(): void {
        $data = new Collection(vec['michael', 'tom']);

        $data = $data->whenEmpty(
            $data ==> $data->push('adam'),
            $data ==> $data->push('taylor'),
        );

        self::assertSame(
            dict(vec['michael', 'tom', 'taylor']),
            $data->toArray(),
        );
    }

    public function testWhenNotEmpty(): void {
        $data = new Collection(vec['michael', 'tom']);

        $data = $data->whenNotEmpty($data ==> $data->push('adam'));

        self::assertSame(dict(vec['michael', 'tom', 'adam']), $data->toArray());

        $data = new Collection(vec<string>[]);

        $data = $data->whenNotEmpty($data ==> $data->push('adam'));

        self::assertSame(dict[], $data->toArray());
    }

    public function testWhenNotEmptyDefault(): void {
        $data = new Collection(vec['michael', 'tom']);

        $data = $data->whenNotEmpty(
            $data ==> $data->push('adam'),
            $data ==> $data->push('taylor'),
        );

        self::assertSame(dict(vec['michael', 'tom', 'adam']), $data->toArray());
    }

    public function testUnless(): void {
        $data = new Collection(vec['michael', 'tom']);

        $data = $data->unless(false, ($data, $_) ==> $data->push('caleb'));

        self::assertSame(
            dict(vec['michael', 'tom', 'caleb']),
            $data->toArray(),
        );

        $data = new Collection(vec['michael', 'tom']);

        $data = $data->unless(true, ($data, $_) ==> $data->push('caleb'));

        self::assertSame(dict(vec['michael', 'tom']), $data->toArray());
    }

    public function testUnlessDefault(): void {
        $data = new Collection(vec['michael', 'tom']);

        $data = $data->unless(
            true,
            ($data, $_) ==> $data->push('caleb'),
            ($data, $_) ==> $data->push('taylor'),
        );

        self::assertSame(
            dict(vec['michael', 'tom', 'taylor']),
            $data->toArray(),
        );
    }

    public function testUnlessEmpty(): void {
        $data = new Collection(vec['michael', 'tom']);

        $data = $data->unlessEmpty($data ==> $data->push('adam'));

        self::assertSame(dict(vec['michael', 'tom', 'adam']), $data->toArray());

        $data = new Collection(vec<string>[]);

        $data = $data->unlessEmpty($data ==> $data->push('adam'));

        self::assertSame(dict[], $data->toArray());
    }

    public function testUnlessEmptyDefault(): void {
        $data = new Collection(vec['michael', 'tom']);

        $data = $data->unlessEmpty(
            $data ==> $data->push('adam'),
            $data ==> $data->push('taylor'),
        );

        self::assertSame(dict(vec['michael', 'tom', 'adam']), $data->toArray());
    }

    public function testUnlessNotEmpty(): void {
        $data = new Collection(vec['michael', 'tom']);

        $data = $data->unlessNotEmpty($data ==> $data->push('adam'));

        self::assertSame(dict(vec['michael', 'tom']), $data->toArray());

        $data = new Collection(vec<string>[]);

        $data = $data->unlessNotEmpty($data ==> $data->push('adam'));

        self::assertSame(dict(vec['adam']), $data->toArray());
    }

    public function testUnlessNotEmptyDefault(): void {
        $data = new Collection(vec['michael', 'tom']);

        $data = $data->unlessNotEmpty(
            $data ==> $data->push('adam'),
            $data ==> $data->push('taylor'),
        );

        self::assertSame(
            dict(vec['michael', 'tom', 'taylor']),
            $data->toArray(),
        );
    }

    public function testHasReturnsValidResults(): void {
        $data = new Collection(
            dict<arraykey, string>[
                'foo' => 'one',
                'bar' => 'two',
                1 => 'three',
            ],
        );
        self::assertTrue($data->has('foo'));
        self::assertTrue($data->has('foo', 'bar', 1));
        self::assertFalse($data->has('foo', 'bar', 1, 'baz'));
        self::assertFalse($data->has('baz'));
    }

    public function testPutAddsItemToCollection(): void {
        $data = new Collection(dict<string, mixed>[]);
        self::assertSame(dict[], $data->toArray());
        $data->put('foo', 1);
        self::assertSame(dict['foo' => 1], $data->toArray());
        $data->put('bar', dict['nested' => 'two']);
        self::assertSame(
            dict['foo' => 1, 'bar' => dict['nested' => 'two']],
            $data->toArray(),
        );
        $data->put('foo', 3);
        self::assertSame(
            dict['foo' => 3, 'bar' => dict['nested' => 'two']],
            $data->toArray(),
        );
    }

    public function testGetWithDefaultValue(): void {
        $data = new Collection(
            dict<string, arraykey>[
                'name' => 'taylor',
                'framework' => 'laravel',
            ],
        );
        self::assertSame('34', (string)$data->get('age', 34));
    }

    public function testWhereNull(): void {
        $data = new Collection(vec<dict<string, mixed>>[
            dict['name' => 'Taylor'],
            dict['name' => null],
            dict['name' => 'Bert'],
            dict['name' => false],
            dict['name' => ''],
        ]);

        self::assertSame(
            dict[1 => dict['name' => null]],
            $data->whereNull($x ==> $x['name'])->all(),
        );

        self::assertSame(dict[], $data->whereNull()->all());
    }

    public function testWhereNullWithoutKey(): void {
        $collection =
            new Collection(vec<mixed>[1, null, 3, 'null', false, true]);
        self::assertSame(dict[1 => null], $collection->whereNull()->all());
    }

    public function testWhereNotNull(): void {
        $originalData = vec<dict<string, mixed>>[
            dict['name' => 'Taylor'],
            dict['name' => null],
            dict['name' => 'Bert'],
            dict['name' => false],
            dict['name' => ''],
        ];
        $data = new Collection($originalData);

        self::assertSame(
            dict[
                0 => dict['name' => 'Taylor'],
                2 => dict['name' => 'Bert'],
                3 => dict['name' => false],
                4 => dict['name' => ''],
            ],
            $data->whereNotNull($x ==> $x['name'])->all(),
        );

        self::assertSame(dict($originalData), $data->whereNotNull()->all());
    }

    public function testWhereNotNullWithoutKey(): void {
        $data = new Collection(vec<mixed>[1, null, 3, 'null', false, true]);

        self::assertSame(
            dict[
                0 => 1,
                2 => 3,
                3 => 'null',
                4 => false,
                5 => true,
            ],
            $data->whereNotNull()->all(),
        );
    }

    public function testCollect(): void {
        $data = Collection::make(dict[
            'a' => 1,
            'b' => 2,
            'c' => 3,
        ])->collect();

        self::assertInstanceOf(Collection::class, $data);

        self::assertSame(
            dict[
                'a' => 1,
                'b' => 2,
                'c' => 3,
            ],
            $data->all(),
        );
    }

    public function testUndot(): void {
        $data = Collection::make(dict[
            'name' => 'Taylor',
            'meta.foo' => 'bar',
            'meta.baz' => 'boom',
            'meta.bam.boom' => 'bip',
        ])->undot();
        self::assertSame(
            dict[
                'name' => 'Taylor',
                'meta' => dict[
                    'foo' => 'bar',
                    'baz' => 'boom',
                    'bam' => dict[
                        'boom' => 'bip',
                    ],
                ],
            ],
            $data->all(),
        );

        $data = Collection::make(dict[
            'foo.0' => 'bar',
            'foo.1' => 'baz',
            'foo.baz' => 'boom',
        ])->undot();
        self::assertSame(
            dict[
                'foo' => dict[
                    0 => 'bar',
                    1 => 'baz',
                    'baz' => 'boom',
                ],
            ],
            $data->all(),
        );
    }

    public function testDot(): void {
        $data = Collection::make(dict<string, mixed>[
            'name' => 'Taylor',
            'meta' => dict<string, mixed>[
                'foo' => 'bar',
                'baz' => 'boom',
                'bam' => dict[
                    'boom' => 'bip',
                ],
            ],
        ])->dot();
        self::assertSame(
            dict[
                'name' => 'Taylor',
                'meta.foo' => 'bar',
                'meta.baz' => 'boom',
                'meta.bam.boom' => 'bip',
            ],
            $data->all(),
        );

        $data = Collection::make(dict[
            'foo' => dict<arraykey, string>[
                0 => 'bar',
                1 => 'baz',
                'baz' => 'boom',
            ],
        ])->dot();
        self::assertSame(
            dict[
                'foo.0' => 'bar',
                'foo.1' => 'baz',
                'foo.baz' => 'boom',
            ],
            $data->all(),
        );
    }

    public function testDotWithDepth(): void {
        $data = Collection::make(dict[
            'name' => 'Taylor',
            'meta' => dict[
                'foo' => 'bar',
                'bam' => dict['boom' => 'bip'],
            ],
        ])->dot(1);
        self::assertSame(
            dict[
                'name' => 'Taylor',
                'meta.foo' => 'bar',
                'meta.bam' => dict['boom' => 'bip'],
            ],
            $data->all(),
        );
    }

    public function testEnsureForScalar(): void {
        $data = Collection::make(vec[1, 2, 3]);
        $data->ensure(vec['int']);

        $data = Collection::make(vec<arraykey>[1, 2, 3, 'foo']);
        self::assertThrows(
            \UnexpectedValueException::class,
            () ==> $data->ensure(vec['int']),
            "Collection should only include [int] items, but 'string' found at position 3.",
        );
    }

    public function testEnsureForObjects(): void {
        $data = Collection::make(
            vec[new \stdClass(), new \stdClass(), new \stdClass()],
        );
        $data->ensure(vec[\stdClass::class]);

        $data = Collection::make(vec<mixed>[
            new \stdClass(),
            new \stdClass(),
            new \stdClass(),
            Collection::class,
        ]);
        self::assertThrows(
            \UnexpectedValueException::class,
            () ==> $data->ensure(vec[\stdClass::class]),
            "Collection should only include [stdClass] items, but 'string' found at position 3.",
        );
    }

    public function testEnsureForInheritance(): void {
        $data = Collection::make(vec[new \Error(), new \Error()]);
        $data->ensure(vec[\Throwable::class]);

        $wrongType = new Collection();
        $data = Collection::make(
            vec<mixed>[new \Error(), new \Error(), $wrongType],
        );
        self::assertThrows(
            \UnexpectedValueException::class,
            () ==> $data->ensure(vec[\Throwable::class]),
            Str\format(
                "Collection should only include [%s] items, but '%s' found at position %d.",
                \Throwable::class,
                \get_class($wrongType),
                2,
            ),
        );
    }

    public function testEnsureForMultipleTypes(): void {
        $data = Collection::make(vec<mixed>[new \Error(), 123]);
        $data->ensure(vec[\Throwable::class, 'int']);

        $wrongType = new Collection();
        $data = Collection::make(
            vec<mixed>[new \Error(), new \Error(), $wrongType],
        );
        self::assertThrows(
            \UnexpectedValueException::class,
            () ==> $data->ensure(vec[\Throwable::class, 'int']),
            Str\format(
                "Collection should only include [%s] items, but '%s' found at position %d.",
                Str\join(vec[\Throwable::class, 'int'], ', '),
                \get_class($wrongType),
                2,
            ),
        );
    }

    public function testPercentageWithFlatCollection(): void {
        $collection = new Collection(vec[1, 1, 2, 2, 2, 3]);

        self::assertSame(
            33.33,
            $collection->percentage(($value, $_) ==> $value === 1),
        );
        self::assertSame(
            50.00,
            $collection->percentage(($value, $_) ==> $value === 2),
        );
        self::assertSame(
            16.67,
            $collection->percentage(($value, $_) ==> $value === 3),
        );
        self::assertSame(
            0.0,
            $collection->percentage(($value, $_) ==> $value === 5),
        );
    }

    public function testPercentageWithNestedCollection(): void {
        $collection = new Collection(vec[
            dict['name' => 'Taylor', 'foo' => 'foo'],
            dict['name' => 'Nuno', 'foo' => 'bar'],
            dict['name' => 'Dries', 'foo' => 'bar'],
            dict['name' => 'Jess', 'foo' => 'baz'],
        ]);

        self::assertSame(
            25.00,
            $collection->percentage(($value, $_) ==> $value['foo'] === 'foo'),
        );
        self::assertSame(
            50.00,
            $collection->percentage(($value, $_) ==> $value['foo'] === 'bar'),
        );
        self::assertSame(
            25.00,
            $collection->percentage(($value, $_) ==> $value['foo'] === 'baz'),
        );
        self::assertSame(
            0.0,
            $collection->percentage(($value, $_) ==> $value['foo'] === 'test'),
        );
    }

    public function testPercentageReturnsNullForEmptyCollections(): void {
        $collection = new Collection(vec<int>[]);

        self::assertNull(
            $collection->percentage(($value, $_) ==> $value === 1),
        );
    }
}

final class CollectionTestTextItem {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Read through the items Collection::shift() returns. */
    public function __construct(public string $text) {}
}

final class CollectionTestFoo {
    public function __construct(public int $foo) {}
}

final class CollectionTestArrayable
    implements \Illuminate\Contracts\Support\Arrayable<string, string> {
    public function __construct(private dict<string, string> $items) {}

    public function toArray(): dict<string, string> {
        return $this->items;
    }
}

final class CollectionTestJsonable
    implements \Illuminate\Contracts\Support\Jsonable {
    public function toJson(int $options = 0): string {
        return \json_encode(dict['foo' => 'bar'], $options) as string;
    }
}

final class CollectionTestJsonSerializeObject implements \JsonSerializable {
    public function jsonSerialize(): dict<string, string> {
        return dict['foo' => 'bar'];
    }
}

final class CollectionTestJsonSerializeToString implements \JsonSerializable {
    public function jsonSerialize(): string {
        return 'foobar';
    }
}

final class CollectionTestMapIntoObject<T> {
    public function __construct(public T $value) {}
}

enum StaffEnum: string as string {
    Taylor = 'Taylor';
    Joe = 'Joe';
    James = 'James';
}

enum CollectionTestEnum: string as string {
    A = 'A';
}

enum CollectionTestBackedEnum: int as int {
    A = 1;
    B = 2;
}

enum CollectionTestStringBackedEnum: string as string {
    A = 'A';
    B = 'B';
}

<<__EntryPoint>>
async function laravel_support_collection_test(): Awaitable<void> {
    await (new SupportCollectionTest())->run();
}
