namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Support\{
    Collection,
    ItemNotFoundException,
    LazyCollection,
    MultipleItemsFoundException,
};
use namespace HH\Lib\{Math, Vec};

/**
 * Port of laravel/framework tests/Support/SupportLazyCollectionIsLazyTest.php,
 * with its Concerns\CountsEnumerations helper.
 *
 * Within ported tests: key-name arguments are accessor callbacks and the
 * value forms of skipUntil, skipWhile, takeUntil and takeWhile are
 * equality callbacks, as in the Collection port; whereBetween takes the
 * bounds as two arguments; has and hasAny take their keys as arguments;
 * the missing keys of has and hasAny are missing integers, and pad's
 * value is 0, since the collections hold ints; spread callbacks are
 * variadic; LazyCollection::times takes its callback, and times(INF) is
 * times(INT64_MAX); make() with a LazyCollection is wrap(); a foreach
 * over the collection reads values only, as LazyCollection is not a
 * KeyedTraversable; and executors return the results they discard.
 * testThrottleIsLazy throttles for a millisecond rather than faking ten
 * seconds of sleep. testTakeUntilTimeoutIsLazy uses the real clock: its
 * second case sets a timeout two seconds ahead and waits for it while
 * the first item is enumerated, where Laravel moves Carbon's test clock.
 * testWhereInstanceOfIsLazy maps rows to Collections rather than
 * stdClass objects.
 *
 * Left out:
 * - testMapIntoIsLazy: mapInto builds dynamic classes.
 * - random(5) in testRandomEnumeratesOnce: random() takes no count, as in
 *   the Collection port.
 * - The 'age', '<=', 2 forms of testHasSoleIsLazy and testHasManyIsLazy
 *   are callbacks, and testEveryIsLazy's every('a', 1) is a callback.
 */
final class SupportLazyCollectionIsLazyTest extends TestCase {
    use Concerns\CountsEnumerations;

    public function testMakeWithClosureIsLazy(): void {
        list($closure, $recorder) = $this->makeGeneratorFunctionWithRecorder();

        new LazyCollection($closure);

        self::assertSame(vec[], $recorder->value);
    }

    public function testMakeWithLazyCollectionIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> LazyCollection::wrap($collection),
        );
    }

    public function testEagerEnumeratesOnce(): void {
        $this->assertEnumeratesOnce($collection ==> {
            $collection = $collection->eager();

            $collection->count();
            return $collection->all();
        });
    }

    public function testChunkIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> $collection->chunk(3));

        $this->assertEnumerates(
            15,
            $collection ==> $collection->chunk(5)->take(3)->all(),
        );
    }

    public function testChunkWhileIsLazy(): void {
        $collection =
            LazyCollection::make(vec['A', 'A', 'B', 'B', 'C', 'C', 'C']);

        $this->assertDoesNotEnumerateCollection(
            $collection,
            $collection ==> $collection->chunkWhile(
                ($current, $_, $chunk) ==> $current === $chunk->last(),
            ),
        );

        $this->assertEnumeratesCollection(
            $collection,
            3,
            $collection ==> $collection->chunkWhile(
                ($current, $_, $chunk) ==> $current === $chunk->last(),
            )
                ->first(),
        );

        $this->assertEnumeratesCollectionOnce(
            $collection,
            $collection ==> $collection->chunkWhile(
                ($current, $_, $chunk) ==> $current === $chunk->last(),
            )
                ->all(),
        );
    }

    public function testChunkByIsLazy(): void {
        $collection =
            LazyCollection::make(vec['A', 'A', 'B', 'B', 'C', 'C', 'C']);

        $this->assertDoesNotEnumerateCollection(
            $collection,
            $collection ==> $collection->chunkBy(($value, $_) ==> $value),
        );

        $this->assertEnumeratesCollection(
            $collection,
            3,
            $collection ==>
                $collection->chunkBy(($value, $_) ==> $value)->first(),
        );

        $this->assertEnumeratesCollectionOnce(
            $collection,
            $collection ==>
                $collection->chunkBy(($value, $_) ==> $value)->all(),
        );
    }

    public function testCollapseIsLazy(): void {
        $collection = LazyCollection::make(vec[
            vec[1, 2, 3],
            vec[4, 5, 6],
            vec[7, 8, 9],
        ]);

        $this->assertDoesNotEnumerateCollection(
            $collection,
            $collection ==> $collection->collapse(),
        );

        $this->assertEnumeratesCollection(
            $collection,
            1,
            $collection ==> $collection->collapse()->take(3)->all(),
        );
    }

    public function testCombineIsLazy(): void {
        $firstEnumerations = new Ref(0);
        $secondEnumerations = new Ref(0);
        $first = $this->countEnumerations(
            $this->make(vec[1, 2]),
            $firstEnumerations,
        );
        $second = $this->countEnumerations(
            $this->make(vec[1, 2]),
            $secondEnumerations,
        );

        $first->combine($second);

        $this->assertEnumerations(0, $firstEnumerations->value);
        $this->assertEnumerations(0, $secondEnumerations->value);

        $first->combine($second)->take(1)->all();

        $this->assertEnumerations(1, $firstEnumerations->value);
        $this->assertEnumerations(1, $secondEnumerations->value);
    }

    public function testConcatIsLazy(): void {
        $firstEnumerations = new Ref(0);
        $secondEnumerations = new Ref(0);
        $first = $this->countEnumerations(
            $this->make(vec[1, 2]),
            $firstEnumerations,
        );
        $second = $this->countEnumerations(
            $this->make(vec[1, 2]),
            $secondEnumerations,
        );

        $first->concat($second);

        $this->assertEnumerations(0, $firstEnumerations->value);
        $this->assertEnumerations(0, $secondEnumerations->value);

        $first->concat($second)->take(2)->all();

        $this->assertEnumerations(2, $firstEnumerations->value);
        $this->assertEnumerations(0, $secondEnumerations->value);

        $firstEnumerations->value = 0;
        $secondEnumerations->value = 0;

        $first->concat($second)->take(3)->all();

        $this->assertEnumerations(2, $firstEnumerations->value);
        $this->assertEnumerations(1, $secondEnumerations->value);
    }

    public function testMultiplyIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> $collection->multiply(2));

        $this->assertEnumeratesCollectionOnce(
            $this->make(vec[1, 2, 3]),
            $collection ==> $collection->multiply(3)->all(),
        );
    }

    public function testContainsIsLazy(): void {
        $this->assertEnumerates(5, $collection ==> $collection->contains(5));
    }

    public function testDoesntContainIsLazy(): void {
        $this->assertEnumerates(
            5,
            $collection ==> $collection->doesntContain(5),
        );
    }

    public function testContainsStrictIsLazy(): void {
        $this->assertEnumerates(
            5,
            $collection ==> $collection->containsStrict(5),
        );
    }

    public function testCountEnumeratesOnce(): void {
        $this->assertEnumeratesOnce($collection ==> $collection->count());
    }

    public function testCountByIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> $collection->countBy());

        $this->assertEnumeratesCollectionOnce(
            $this->make(vec[1, 2, 2, 3]),
            $collection ==> $collection->countBy()->all(),
        );
    }

    public function testCrossJoinIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->crossJoin(vec[1]),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->crossJoin(vec[1], vec[2])->all(),
        );
    }

    public function testDiffIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->diff(vec[1, 2]),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->diff(vec[1, 2])->all(),
        );
    }

    public function testDiffAssocIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->diffAssoc(vec[1, 2]),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->diffAssoc(vec[1, 2])->all(),
        );
    }

    public function testDiffAssocUsingIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==>
                $collection->diffAssocUsing(vec[1, 2], ($a, $b) ==> $a <=> $b),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection
                ->diffAssocUsing(vec[1, 2], ($a, $b) ==> $a <=> $b)
                ->all(),
        );
    }

    public function testDiffKeysIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->diffKeys(vec[1, 2]),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->diffKeys(vec[1, 2])->all(),
        );
    }

    public function testDiffKeysUsingIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==>
                $collection->diffKeysUsing(vec[1, 2], ($a, $b) ==> $a <=> $b),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection
                ->diffKeysUsing(vec[1, 2], ($a, $b) ==> $a <=> $b)
                ->all(),
        );
    }

    public function testDiffUsingIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==>
                $collection->diffUsing(vec[1, 2], ($a, $b) ==> $a <=> $b),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection
                ->diffUsing(vec[1, 2], ($a, $b) ==> $a <=> $b)
                ->all(),
        );
    }

    public function testDuplicatesIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->duplicates(),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->duplicates()->all(),
        );
    }

    public function testDuplicatesStrictIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->duplicatesStrict(),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->duplicatesStrict()->all(),
        );
    }

    public function testEachIsLazy(): void {
        $this->assertEnumerates(
            5,
            $collection ==>
                $collection->each(($value, $_) ==> $value === 5 ? false : null),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->each(($_, $_) ==> null),
        );

        $this->assertEnumerates(5, $collection ==> {
            foreach ($collection as $value) {
                if ($value === 5) return false;
            }
            return null;
        });

        $this->assertEnumeratesOnce($collection ==> {
            foreach ($collection as $_) {
                // Silence is golden!
            }
        });
    }

    public function testEachSpreadIsLazy(): void {
        $data = $this->make(vec[vec[1, 2], vec[3, 4], vec[5, 6], vec[7, 8]]);

        $this->assertEnumeratesCollection(
            $data,
            2,
            $collection ==> $collection->eachSpread(
                (mixed ...$arguments) ==> $arguments[0] === 3 ? false : null,
            ),
        );

        $this->assertEnumeratesCollectionOnce(
            $data,
            $collection ==> $collection->eachSpread((mixed ...$_) ==> null),
        );
    }

    public function testEveryIsLazy(): void {
        $this->assertEnumerates(
            2,
            $collection ==> $collection->every(($value, $_) ==> $value === 1),
        );

        $data =
            $this->make(vec[dict['a' => 1], dict['a' => 2], dict['a' => 3]]);

        $this->assertEnumeratesCollection(
            $data,
            2,
            $collection ==>
                $collection->every(($item, $_) ==> $item['a'] === 1),
        );
    }

    public function testExceptIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->except(vec[1, 2]),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->except(vec[1, 2])->all(),
        );
    }

    public function testFilterIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->filter(($value, $_) ==> $value > 5),
        );

        $this->assertEnumeratesOnce(
            $collection ==>
                $collection->filter(($value, $_) ==> $value > 5)->all(),
        );
    }

    public function testFirstIsLazy(): void {
        $this->assertEnumerates(1, $collection ==> $collection->first());

        $this->assertEnumerates(
            2,
            $collection ==> $collection->first(($value, $_) ==> $value === 2),
        );
    }

    public function testFirstWhereIsLazy(): void {
        $data =
            $this->make(vec[dict['a' => 1], dict['a' => 2], dict['a' => 3]]);

        $this->assertEnumeratesCollection(
            $data,
            2,
            $collection ==> $collection->firstWhere($item ==> $item['a'], 2),
        );
    }

    public function testFlatMapIsLazy(): void {
        $data = $this->make(vec[1, 2, 3, 4, 5]);

        $this->assertDoesNotEnumerateCollection(
            $data,
            $collection ==> $collection->flatMap(($value, $_) ==> vec[$value]),
        );

        $this->assertEnumeratesCollection(
            $data,
            3,
            $collection ==> $collection
                ->flatMap(($value, $_) ==> Vec\range(1, $value))
                ->take(5)
                ->all(),
        );
    }

    public function testFlattenIsLazy(): void {
        $data = $this->make(vec[1, vec[2, 3], vec[4, 5], vec[6, 7]]);

        $this->assertDoesNotEnumerateCollection(
            $data,
            $collection ==> $collection->flatten(),
        );

        $this->assertEnumeratesCollection(
            $data,
            2,
            $collection ==> $collection->flatten()->take(3)->all(),
        );
    }

    public function testFlipIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> $collection->flip());

        $this->assertEnumerates(
            2,
            $collection ==> $collection->flip()->take(2)->all(),
        );
    }

    public function testForPageIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->forPage(2, 10),
        );

        $this->assertEnumerates(
            20,
            $collection ==> $collection->forPage(2, 10)->all(),
        );
    }

    public function testGetIsLazy(): void {
        $this->assertEnumerates(5, $collection ==> $collection->get(4));
    }

    public function testGroupByIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->groupBy(($value, $_) ==> $value % 5),
        );

        $this->assertEnumeratesOnce(
            $collection ==>
                $collection->groupBy(($value, $_) ==> $value % 5)->all(),
        );
    }

    public function testHasIsLazy(): void {
        $this->assertEnumerates(5, $collection ==> $collection->has(4));

        $this->assertEnumeratesOnce($collection ==> $collection->has(1000));
    }

    public function testHasAnyIsLazy(): void {
        $this->assertEnumerates(5, $collection ==> $collection->hasAny(4));

        $this->assertEnumerates(2, $collection ==> $collection->hasAny(1, 4));

        $this->assertEnumeratesOnce(
            $collection ==> $collection->hasAny(1000, 1001),
        );
    }

    public function testImplodeEnumeratesOnce(): void {
        $this->assertEnumeratesOnce($collection ==> $collection->implode(', '));
    }

    public function testIntersectIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->intersect(vec[1, 2, 3]),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->intersect(vec[1, 2, 3])->all(),
        );
    }

    public function testIntersectUsingIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==>
                $collection->intersectUsing(vec[1, 2], ($a, $b) ==> $a <=> $b),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection
                ->intersectUsing(vec[1, 2], ($a, $b) ==> $a <=> $b)
                ->all(),
        );
    }

    public function testIntersectAssocIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->intersectAssoc(vec[1, 2]),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->intersectAssoc(vec[1, 2])->all(),
        );
    }

    public function testIntersectAssocUsingIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->intersectAssocUsing(
                vec[1, 2],
                ($a, $b) ==> $a <=> $b,
            ),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection
                ->intersectAssocUsing(vec[1, 2], ($a, $b) ==> $a <=> $b)
                ->all(),
        );
    }

    public function testIntersectByKeysIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->intersectByKeys(vec[1, 2, 3]),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->intersectByKeys(vec[1, 2, 3])->all(),
        );
    }

    public function testIsEmptyIsLazy(): void {
        $this->assertEnumerates(1, $collection ==> $collection->isEmpty());
    }

    public function testIsNotEmptyIsLazy(): void {
        $this->assertEnumerates(1, $collection ==> $collection->isNotEmpty());
    }

    public function testContainsOneItemIsLazy(): void {
        $this->assertEnumerates(
            2,
            $collection ==> $collection->containsOneItem(),
        );
    }

    public function testHasSoleIsLazy(): void {
        $this->assertEnumerates(2, $collection ==> $collection->hasSole());

        $this->assertEnumerates(
            2,
            $collection ==> $collection->hasSole(($item, $_) ==> $item <= 2),
        );

        $this->assertEnumeratesCollection(
            LazyCollection::times(10, $i ==> dict['age' => $i]),
            2,
            $collection ==>
                $collection->hasSole(($item, $_) ==> $item['age'] <= 2),
        );
    }

    public function testHasManyIsLazy(): void {
        $this->assertEnumerates(2, $collection ==> $collection->hasMany());

        $this->assertEnumerates(
            2,
            $collection ==> $collection->hasMany(($item, $_) ==> $item <= 2),
        );

        $this->assertEnumeratesCollection(
            LazyCollection::times(10, $i ==> dict['age' => $i]),
            2,
            $collection ==>
                $collection->hasMany(($item, $_) ==> $item['age'] <= 2),
        );
    }

    public function testJoinIsLazy(): void {
        $this->assertEnumeratesOnce(
            $collection ==> $collection->join(', ', ' and '),
        );
    }

    public function testJsonSerializeEnumeratesOnce(): void {
        $this->assertEnumeratesOnce(
            $collection ==> $collection->jsonSerialize(),
        );
    }

    public function testKeyByIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==>
                $collection->keyBy(($value, $_) ==> 'key-of-'.$value),
        );

        $this->assertEnumerates(
            2,
            $collection ==> $collection
                ->keyBy(($value, $_) ==> 'key-of-'.$value)
                ->take(2)
                ->all(),
        );
    }

    public function testKeysIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> $collection->keys());

        $this->assertEnumerates(
            2,
            $collection ==> $collection->keys()->take(2)->all(),
        );
    }

    public function testLastEnumeratesOnce(): void {
        $this->assertEnumeratesOnce($collection ==> $collection->last());
    }

    public function testMapIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->map(($value, $_) ==> $value + 1),
        );

        $this->assertEnumerates(
            2,
            $collection ==>
                $collection->map(($value, $_) ==> $value + 1)->take(2)->all(),
        );
    }

    public function testMapSpreadIsLazy(): void {
        $data = $this->make(vec[vec[1, 2], vec[3, 4], vec[5, 6], vec[7, 8]]);

        $this->assertDoesNotEnumerateCollection(
            $data,
            $collection ==> $collection->mapSpread(
                (mixed ...$arguments) ==> ($arguments[0] as int) +
                    ($arguments[1] as int) +
                    ($arguments[2] as int),
            ),
        );

        $this->assertEnumeratesCollection(
            $data,
            2,
            $collection ==> $collection->mapSpread(
                (mixed ...$arguments) ==> ($arguments[0] as int) +
                    ($arguments[1] as int) +
                    ($arguments[2] as int),
            )
                ->take(2)
                ->all(),
        );
    }

    public function testMapToDictionaryIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->mapToDictionary(
                ($value, $key) ==> tuple($value, $key),
            ),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection
                ->mapToDictionary(($value, $key) ==> tuple($value, $key))
                ->all(),
        );
    }

    public function testMapToGroupsIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->mapToGroups(
                ($value, $key) ==> tuple($value, $key),
            ),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection
                ->mapToGroups(($value, $key) ==> tuple($value, $key))
                ->all(),
        );
    }

    public function testMapWithKeysIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->mapWithKeys(
                ($value, $key) ==> dict[$value => $key],
            ),
        );

        $this->assertEnumerates(
            2,
            $collection ==> $collection
                ->mapWithKeys(($value, $key) ==> dict[$value => $key])
                ->take(2)
                ->all(),
        );
    }

    public function testMaxEnumeratesOnce(): void {
        $this->assertEnumeratesOnce($collection ==> $collection->max());
    }

    public function testMedianEnumeratesOnce(): void {
        $this->assertEnumeratesOnce($collection ==> $collection->median());
    }

    public function testAvgEnumeratesOnce(): void {
        $this->assertEnumeratesOnce($collection ==> $collection->avg());
    }

    public function testMergeIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->merge(vec[1, 2, 3]),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->merge(vec[1, 2, 3])->all(),
        );
    }

    public function testMergeRecursiveIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->mergeRecursive(vec[1, 2, 3]),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->mergeRecursive(vec[1, 2, 3])->all(),
        );
    }

    public function testMinEnumeratesOnce(): void {
        $this->assertEnumeratesOnce($collection ==> $collection->min());
    }

    public function testModeEnumeratesOnce(): void {
        $this->assertEnumeratesOnce($collection ==> $collection->mode());
    }

    public function testNthIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> $collection->nth(5));

        $this->assertEnumerates(
            11,
            $collection ==> $collection->nth(5)->take(3)->all(),
        );
    }

    public function testOnlyIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->only(vec[5, 6, 7]),
        );

        $this->assertEnumerates(
            8,
            $collection ==> $collection->only(vec[5, 6, 7])->all(),
        );
    }

    public function testPadIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> {
            $collection->pad(200, 0);
            return $collection->pad(-200, 0);
        });

        $this->assertEnumeratesOnce(
            $collection ==> $collection->pad(20, 0)->all(),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->pad(-20, 0)->all(),
        );
    }

    public function testPartitionEnumeratesOnce(): void {
        $this->assertEnumeratesOnce(
            $collection ==>
                $collection->partition(($value, $_) ==> $value > 10),
        );
    }

    public function testPipeDoesNotEnumerate(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->pipe($_ ==> null),
        );
    }

    public function testPluckIsLazy(): void {
        $data = $this->make(
            vec[dict['a' => 1], dict['a' => 2], dict['a' => 3], dict['a' => 4]],
        );

        $this->assertDoesNotEnumerateCollection(
            $data,
            $collection ==> $collection->pluck($item ==> $item['a']),
        );

        $this->assertEnumeratesCollectionOnce(
            $data,
            $collection ==> $collection->pluck($item ==> $item['a'])->all(),
        );
    }

    public function testRandomEnumeratesOnce(): void {
        $this->assertEnumeratesOnce($collection ==> $collection->random());
    }

    public function testRangeIsLazy(): void {
        $data = LazyCollection::range(10, 1000);

        $this->assertDoesNotEnumerateCollection(
            $data,
            $collection ==> $collection->take(50),
        );

        $this->assertEnumeratesCollection(
            $data,
            5,
            $collection ==> $collection->take(5)->all(),
        );
    }

    public function testReduceIsLazy(): void {
        $this->assertEnumerates(1, $collection ==> {
            $this->rescue(
                () ==> $collection->reduce(
                    ($_, $_, $_) ==> {
                        throw new \Exception('Short-circuit');
                    },
                    0,
                ),
            );
        });

        $this->assertEnumeratesOnce(
            $collection ==> $collection->reduce(
                ($total, $value, $_) ==> $total + $value,
                0,
            ),
        );
    }

    public function testReduceSpreadIsLazy(): void {
        $this->assertEnumerates(1, $collection ==> {
            $this->rescue(
                () ==> $collection->reduceSpread(
                    (mixed ...$_) ==> {
                        throw new \Exception('Short-circuit');
                    },
                    0,
                    0,
                ),
            );
        });

        $this->assertEnumeratesOnce(
            $collection ==> $collection->reduceSpread(
                (mixed ...$arguments) ==> {
                    $value = $arguments[2] as int;
                    return vec[
                        ($arguments[0] as int) + $value,
                        Math\maxva($arguments[1] as int, $value),
                    ];
                },
                0,
                0,
            ),
        );
    }

    public function testRejectIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==>
                $collection->reject(($value, $_) ==> $value % 2 !== 0),
        );

        $this->assertEnumeratesOnce(
            $collection ==>
                $collection->reject(($value, $_) ==> $value % 2 !== 0)->all(),
        );
    }

    public function testRememberIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> $collection->remember());

        $this->assertEnumeratesOnce($collection ==> {
            $collection = $collection->remember();
            $collection->all();
            return $collection->all();
        });

        $this->assertEnumerates(5, $collection ==> {
            $collection = $collection->remember();
            $collection->take(5)->all();
            return $collection->take(5)->all();
        });
    }

    public function testReplaceIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->replace(dict[5 => 50, 10 => 100]),
        );

        $this->assertEnumeratesOnce(
            $collection ==>
                $collection->replace(dict[5 => 50, 10 => 100])->all(),
        );
    }

    public function testReplaceRecursiveIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==>
                $collection->replaceRecursive(dict[5 => 'a', 10 => 'b']),
        );

        $this->assertEnumeratesOnce(
            $collection ==>
                $collection->replaceRecursive(dict[5 => 'a', 10 => 'b'])->all(),
        );
    }

    public function testReverseIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> $collection->reverse());

        $this->assertEnumeratesOnce(
            $collection ==> $collection->reverse()->all(),
        );
    }

    public function testSearchIsLazy(): void {
        $this->assertEnumerates(5, $collection ==> $collection->search(5));

        $this->assertEnumeratesOnce(
            $collection ==> $collection->search('missing'),
        );
    }

    public function testShuffleIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> $collection->shuffle());

        $this->assertEnumeratesOnce(
            $collection ==> $collection->shuffle()->all(),
        );
    }

    public function testSlidingIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> $collection->sliding());

        $this->assertEnumerates(
            2,
            $collection ==> $collection->sliding()->take(1)->all(),
        );

        $this->assertEnumerates(
            3,
            $collection ==> $collection->sliding()->take(2)->all(),
        );

        $this->assertEnumerates(
            13,
            $collection ==> $collection->sliding(3, 5)->take(3)->all(),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->sliding()->all(),
        );
    }

    public function testSkipIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> $collection->skip(10));

        $this->assertEnumerates(
            12,
            $collection ==> $collection->skip(10)->take(2)->all(),
        );
    }

    public function testSkipUntilIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->skipUntil(
                ($item, $_) ==> $item === Math\INT64_MAX,
            ),
        );

        $this->assertEnumerates(
            10,
            $collection ==>
                $collection->skipUntil(($item, $_) ==> $item === 10)->first(),
        );

        $this->assertEnumerates(
            10,
            $collection ==>
                $collection->skipUntil(($item, $_) ==> $item === 10)->first(),
        );
    }

    public function testSkipWhileIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->skipWhile(($item, $_) ==> $item === 1),
        );

        $this->assertEnumerates(
            2,
            $collection ==>
                $collection->skipWhile(($item, $_) ==> $item === 1)->first(),
        );

        $this->assertEnumerates(
            10,
            $collection ==>
                $collection->skipWhile(($item, $_) ==> $item < 10)->first(),
        );
    }

    public function testSliceIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> {
            $collection->slice(2);
            $collection->slice(2, 2);
            return $collection->slice(-2, 2);
        });

        $this->assertEnumerates(
            4,
            $collection ==> $collection->slice(2)->take(2)->all(),
        );

        $this->assertEnumerates(
            4,
            $collection ==> $collection->slice(2, 2)->all(),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->slice(-2, 2)->all(),
        );
    }

    public function testFindFirstOrFailIsLazy(): void {
        $this->assertEnumerates(1, $collection ==> $collection->firstOrFail());

        $this->assertEnumerates(
            1,
            $collection ==>
                $collection->firstOrFail(($item, $_) ==> $item === 1),
        );

        $this->assertEnumerates(100, $collection ==> {
            try {
                $collection->firstOrFail(($item, $_) ==> $item === 101);
            } catch (ItemNotFoundException $_) {
                //
            }
        });

        $this->assertEnumerates(
            2,
            $collection ==>
                $collection->firstOrFail(($item, $_) ==> $item % 2 === 0),
        );
    }

    public function testSomeIsLazy(): void {
        $this->assertEnumerates(
            5,
            $collection ==> $collection->some(($value, $_) ==> $value === 5),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->some(($_, $_) ==> false),
        );
    }

    public function testSoleIsLazy(): void {
        $this->assertEnumerates(2, $collection ==> {
            try {
                $collection->sole();
            } catch (MultipleItemsFoundException $_) {
                //
            }
        });

        $this->assertEnumeratesOnce(
            $collection ==> $collection->sole(($item, $_) ==> $item === 1),
        );

        $this->assertEnumerates(4, $collection ==> {
            try {
                $collection->sole(($item, $_) ==> $item % 2 === 0);
            } catch (MultipleItemsFoundException $_) {
                //
            }
        });
    }

    public function testSortIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> $collection->sort());

        $this->assertEnumeratesOnce($collection ==> $collection->sort()->all());
    }

    public function testSortDescIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> $collection->sortDesc());

        $this->assertEnumeratesOnce(
            $collection ==> $collection->sortDesc()->all(),
        );
    }

    public function testSortByIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->sortBy(($value, $_) ==> $value),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->sortBy(($value, $_) ==> $value)->all(),
        );
    }

    public function testSortByDescIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->sortByDesc(($value, $_) ==> $value),
        );

        $this->assertEnumeratesOnce(
            $collection ==>
                $collection->sortByDesc(($value, $_) ==> $value)->all(),
        );
    }

    public function testSortKeysIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> $collection->sortKeys());

        $this->assertEnumeratesOnce(
            $collection ==> $collection->sortKeys()->all(),
        );
    }

    public function testSortKeysDescIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->sortKeysDesc(),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->sortKeysDesc()->all(),
        );
    }

    public function testSplitIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> $collection->split(4));

        $this->assertEnumeratesOnce(
            $collection ==> $collection->split(4)->all(),
        );
    }

    public function testSumEnumeratesOnce(): void {
        $this->assertEnumeratesOnce($collection ==> $collection->sum());
    }

    public function testTakeIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> $collection->take(10));

        $this->assertEnumerates(
            10,
            $collection ==> $collection->take(10)->all(),
        );
    }

    public function testTakeUntilIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->takeUntil(
                ($item, $_) ==> $item === Math\INT64_MAX,
            ),
        );

        $this->assertEnumerates(
            10,
            $collection ==>
                $collection->takeUntil(($item, $_) ==> $item === 10)->all(),
        );

        $this->assertEnumerates(
            10,
            $collection ==>
                $collection->takeUntil(($item, $_) ==> $item === 10)->all(),
        );
    }

    public function testTakeUntilTimeoutIsLazy(): void {
        $timeout = new \DateTimeImmutable('@'.(string)\time());

        $this->assertDoesNotEnumerateCollection(
            LazyCollection::times(100, $i ==> $i),
            $collection ==> $collection->takeUntilTimeout($timeout)->all(),
        );

        $soon = \time() + 2;
        $source = LazyCollection::times(100, $i ==> $i)->tapEach(($_, $_) ==> {
            while (\time() < $soon)
                \usleep(10000);
        });

        $this->assertEnumeratesCollection(
            $source,
            1,
            $collection ==> $collection
                ->takeUntilTimeout(new \DateTimeImmutable('@'.(string)$soon))
                ->all(),
        );

        $later = new \DateTimeImmutable('@'.(string)(\time() + 60));

        $this->assertEnumeratesCollectionOnce(
            LazyCollection::times(100, $i ==> $i),
            $collection ==> $collection->takeUntilTimeout($later)->all(),
        );
    }

    public function testTakeWhileIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->takeWhile(($item, $_) ==> $item === 0),
        );

        $this->assertEnumerates(
            1,
            $collection ==>
                $collection->takeWhile(($item, $_) ==> $item === 0)->all(),
        );

        $this->assertEnumerates(
            10,
            $collection ==>
                $collection->takeWhile(($item, $_) ==> $item < 10)->all(),
        );
    }

    public function testTapDoesNotEnumerate(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->tap($_ ==> null),
        );
    }

    public function testTapEachIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->tapEach(($_, $_) ==> null),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->tapEach(($_, $_) ==> null)->all(),
        );
    }

    public function testThrottleIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->throttle(0.001),
        );

        $this->assertEnumerates(
            5,
            $collection ==> $collection->throttle(0.001)->take(5)->all(),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->throttle(0.001)->all(),
        );
    }

    public function testTimesIsLazy(): void {
        $data = LazyCollection::times(Math\INT64_MAX, $i ==> $i);

        $this->assertEnumeratesCollection(
            $data,
            2,
            $collection ==> $collection->take(2)->all(),
        );
    }

    public function testToArrayEnumeratesOnce(): void {
        $this->assertEnumeratesOnce($collection ==> $collection->toArray());
    }

    public function testToJsonEnumeratesOnce(): void {
        $this->assertEnumeratesOnce($collection ==> $collection->toJson());
    }

    public function testUnionIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->union(vec[4, 5, 6]),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->union(vec[4, 5, 6])->all(),
        );
    }

    public function testUniqueIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> $collection->unique());

        $this->assertEnumeratesOnce(
            $collection ==> $collection->unique()->all(),
        );
    }

    public function testUniqueStrictIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->uniqueStrict(),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->uniqueStrict()->all(),
        );
    }

    public function testUnlessDoesNotEnumerate(): void {
        $this->assertDoesNotEnumerate($collection ==> {
            $collection->unless(true, ($_, $_) ==> null);
            return $collection->unless(false, ($_, $_) ==> null);
        });
    }

    public function testUnlessEmptyIsLazy(): void {
        $this->assertEnumerates(
            1,
            $collection ==> $collection->unlessEmpty($_ ==> null),
        );
    }

    public function testUnlessNotEmptyIsLazy(): void {
        $this->assertEnumerates(
            1,
            $collection ==> $collection->unlessNotEmpty($_ ==> null),
        );
    }

    public function testUnwrapEnumeratesOne(): void {
        $this->assertEnumeratesOnce(
            $collection ==> LazyCollection::unwrap($collection),
        );
    }

    public function testValuesIsLazy(): void {
        $this->assertDoesNotEnumerate($collection ==> $collection->values());

        $this->assertEnumerates(
            2,
            $collection ==> $collection->values()->take(2)->all(),
        );
    }

    public function testWhenDoesNotEnumerate(): void {
        $this->assertDoesNotEnumerate($collection ==> {
            $collection->when(true, ($_, $_) ==> null);
            return $collection->when(false, ($_, $_) ==> null);
        });
    }

    public function testWhenEmptyIsLazy(): void {
        $this->assertEnumerates(
            1,
            $collection ==> $collection->whenEmpty($_ ==> null),
        );
    }

    public function testWhenNotEmptyIsLazy(): void {
        $this->assertEnumerates(
            1,
            $collection ==> $collection->whenNotEmpty($_ ==> null),
        );
    }

    public function testWhereIsLazy(): void {
        $data = $this->rows();

        $this->assertDoesNotEnumerateCollection(
            $data,
            $collection ==> $collection->where($item ==> $item['a'], 3, '<'),
        );

        $this->assertEnumeratesCollection(
            $data,
            1,
            $collection ==> $collection->where($item ==> $item['a'], 3, '<')
                ->take(1)
                ->all(),
        );
    }

    public function testWhereBetweenIsLazy(): void {
        $data = $this->rows();

        $this->assertDoesNotEnumerateCollection(
            $data,
            $collection ==>
                $collection->whereBetween($item ==> $item['a'], vec[2, 4]),
        );

        $this->assertEnumeratesCollection(
            $data,
            2,
            $collection ==> $collection
                ->whereBetween($item ==> $item['a'], vec[2, 4])
                ->take(1)
                ->all(),
        );
    }

    public function testWhereInIsLazy(): void {
        $data = $this->rows();

        $this->assertDoesNotEnumerateCollection(
            $data,
            $collection ==>
                $collection->whereIn($item ==> $item['a'], vec[2, 3]),
        );

        $this->assertEnumeratesCollection(
            $data,
            2,
            $collection ==> $collection
                ->whereIn($item ==> $item['a'], vec[2, 3])
                ->take(1)
                ->all(),
        );
    }

    public function testWhereInstanceOfIsLazy(): void {
        $data = (
            new LazyCollection((): \Generator<string, mixed, void> ==> {
                yield 'a' => 0;
            })
        )
            ->concat(
                $this->rows()->map(
                    ($item, $_) ==> new Collection(Shapes::toDict($item)),
                ),
            );

        $this->assertDoesNotEnumerateCollection(
            $data,
            $collection ==> $collection->whereInstanceOf(nameof Collection),
        );

        $this->assertEnumeratesCollection(
            $data,
            2,
            $collection ==>
                $collection->whereInstanceOf(nameof Collection)->take(1)->all(),
        );
    }

    public function testWhereInStrictIsLazy(): void {
        $data = $this->rows();

        $this->assertDoesNotEnumerateCollection(
            $data,
            $collection ==>
                $collection->whereInStrict($item ==> $item['a'], vec['2', 3]),
        );

        $this->assertEnumeratesCollection(
            $data,
            3,
            $collection ==> $collection
                ->whereInStrict($item ==> $item['a'], vec['2', 3])
                ->take(1)
                ->all(),
        );
    }

    public function testWhereNotBetweenIsLazy(): void {
        $data = $this->rows();

        $this->assertDoesNotEnumerateCollection(
            $data,
            $collection ==>
                $collection->whereNotBetween($item ==> $item['a'], vec[1, 2]),
        );

        $this->assertEnumeratesCollection(
            $data,
            3,
            $collection ==> $collection
                ->whereNotBetween($item ==> $item['a'], vec[1, 2])
                ->take(1)
                ->all(),
        );
    }

    public function testWhereNotInIsLazy(): void {
        $data = $this->rows();

        $this->assertDoesNotEnumerateCollection(
            $data,
            $collection ==>
                $collection->whereNotIn($item ==> $item['a'], vec[1, 2]),
        );

        $this->assertEnumeratesCollection(
            $data,
            3,
            $collection ==> $collection
                ->whereNotIn($item ==> $item['a'], vec[1, 2])
                ->take(1)
                ->all(),
        );
    }

    public function testWhereNotInStrictIsLazy(): void {
        $data = $this->rows();

        $this->assertDoesNotEnumerateCollection(
            $data,
            $collection ==> $collection->whereNotInStrict(
                $item ==> $item['a'],
                vec['1', 2],
            ),
        );

        $this->assertEnumeratesCollection(
            $data,
            2,
            $collection ==> $collection
                ->whereNotInStrict($item ==> $item['a'], vec[1, '2'])
                ->take(1)
                ->all(),
        );
    }

    public function testWhereNotNullIsLazy(): void {
        $data = $this->make(
            vec[
                dict['a' => 1],
                dict['a' => null],
                dict['a' => 2],
                dict['a' => 3],
            ],
        );

        $this->assertDoesNotEnumerateCollection(
            $data,
            $collection ==> $collection->whereNotNull($item ==> $item['a']),
        );

        $this->assertEnumeratesCollectionOnce(
            $data,
            $collection ==>
                $collection->whereNotNull($item ==> $item['a'])->all(),
        );

        $data = $this->make(vec[1, null, 2, null, 3]);

        $this->assertDoesNotEnumerateCollection(
            $data,
            $collection ==> $collection->whereNotNull(),
        );

        $this->assertEnumeratesCollectionOnce(
            $data,
            $collection ==> $collection->whereNotNull()->all(),
        );
    }

    public function testWhereNullIsLazy(): void {
        $data = $this->make(
            vec[
                dict['a' => 1],
                dict['a' => null],
                dict['a' => 2],
                dict['a' => 3],
            ],
        );

        $this->assertDoesNotEnumerateCollection(
            $data,
            $collection ==> $collection->whereNull($item ==> $item['a']),
        );

        $this->assertEnumeratesCollectionOnce(
            $data,
            $collection ==> $collection->whereNull($item ==> $item['a'])->all(),
        );

        $data = $this->make(vec[1, null, 2, null, 3]);

        $this->assertDoesNotEnumerateCollection(
            $data,
            $collection ==> $collection->whereNull(),
        );

        $this->assertEnumeratesCollectionOnce(
            $data,
            $collection ==> $collection->whereNull()->all(),
        );
    }

    public function testWhereStrictIsLazy(): void {
        $data = $this->rows();

        $this->assertDoesNotEnumerateCollection(
            $data,
            $collection ==> $collection->whereStrict($item ==> $item['a'], 2),
        );

        $this->assertEnumeratesCollection(
            $data,
            2,
            $collection ==> $collection->whereStrict($item ==> $item['a'], 2)
                ->take(1)
                ->all(),
        );
    }

    public function testWithHeartbeatIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> $collection->withHeartbeat(1, () ==> {
                // Heartbeat callback
            }),
        );

        $this->assertEnumeratesOnce(
            $collection ==> $collection->withHeartbeat(1, () ==> {
                // Heartbeat callback
            })
                ->all(),
        );
    }

    public function testWrapIsLazy(): void {
        $this->assertDoesNotEnumerate(
            $collection ==> LazyCollection::wrap($collection),
        );

        $this->assertEnumeratesOnce(
            $collection ==> LazyCollection::wrap($collection)->all(),
        );
    }

    public function testZipIsLazy(): void {
        $firstEnumerations = new Ref(0);
        $secondEnumerations = new Ref(0);
        $first = $this->countEnumerations(
            $this->make(vec[1, 2]),
            $firstEnumerations,
        );
        $second = $this->countEnumerations(
            $this->make(vec[1, 2]),
            $secondEnumerations,
        );

        $first->zip($second);

        $this->assertEnumerations(0, $firstEnumerations->value);
        $this->assertEnumerations(0, $secondEnumerations->value);

        $first->zip($second)->take(1)->all();

        $this->assertEnumerations(1, $firstEnumerations->value);
        $this->assertEnumerations(1, $secondEnumerations->value);
    }

    private function make<Tk as arraykey, Tv>(
        KeyedTraversable<Tk, Tv> $source,
    ): LazyCollection<Tk, Tv> {
        return LazyCollection::make($source);
    }

    // The rows most where tests use.
    private function rows(): LazyCollection<int, shape('a' => int)> {
        return $this->make(
            vec[
                shape('a' => 1),
                shape('a' => 2),
                shape('a' => 3),
                shape('a' => 4),
            ],
        );
    }

    private function rescue((function(): mixed) $callback): void {
        try {
            $callback();
        } catch (\Exception $_) {
            // Silence is golden
        }
    }
}

<<__EntryPoint>>
async function laravel_support_lazy_collection_is_lazy_test(): Awaitable<void> {
    await (new SupportLazyCollectionIsLazyTest())->run();
}
