namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Support\{Collection, LazyCollection};
use namespace HH\Lib\Vec;

/**
 * Port of laravel/framework tests/Support/SupportLazyCollectionTest.php.
 *
 * Within ported tests: all() returns a dict, so expected arrays are dicts;
 * closures over by-reference sources read Refs; a Collection source is
 * Collection::lazy(), as make() takes containers and the constructor takes
 * a generator function; the non-generator function returns a vec, as the
 * source function must return a traversable (Laravel wraps a scalar
 * result with Arr::wrap); HHVM generators start on their first next(), so
 * testRememberWithTwoRunners calls next() once on each new iterator; the
 * shuffled users are found with some(), and testDoesntContain's users
 * with whole rows, as contains() takes a value, as in the Collection
 * port.
 *
 * The clock- and sleep-dependent tests use the real clock, as there is no
 * Carbon test clock or Sleep fake: testTakeUntilTimeout sets a timeout two
 * seconds ahead and waits for it while the second item is enumerated;
 * testThrottle throttles three items by 50ms and checks the elapsed time;
 * testWithHeartbeat checks that a zero-second heartbeat beats before each
 * item and an hour-long one never does.
 *
 * Left out:
 * - testThrottleAccountsForTimePassed: needs the Sleep fake and a test
 *   clock to measure each sleep.
 * - testRandomPreservesKeys: random() takes no count, as in the
 *   Collection port.
 * - The callback forms of testAfter and testBefore, and the operator and
 *   callback forms of testDoesntContain: before, after and doesntContain
 *   take values, as in the Collection port.
 */
final class SupportLazyCollectionTest extends TestCase {

    public function testCanCreateEmptyCollection(): void {
        self::assertSame(dict[], LazyCollection::make()->all());
        self::assertSame(dict[], LazyCollection::empty()->all());
    }

    public function testCanCreateCollectionFromArray(): void {
        $array = vec[1, 2, 3];

        $data = LazyCollection::make($array);

        self::assertSame(dict($array), $data->all());

        $array = dict['a' => 1, 'b' => 2, 'c' => 3];

        $data = LazyCollection::make($array);

        self::assertSame($array, $data->all());
    }

    public function testCanCreateCollectionFromArrayable(): void {
        $array = vec[1, 2, 3];

        $data = (new Collection($array))->lazy();

        self::assertSame(dict($array), $data->all());

        $array = dict['a' => 1, 'b' => 2, 'c' => 3];

        $data = (new Collection($array))->lazy();

        self::assertSame($array, $data->all());
    }

    public function testCanCreateCollectionFromGeneratorFunction(): void {
        $data = new LazyCollection(() ==> {
            yield 1;
            yield 2;
            yield 3;
        });

        self::assertSame(dict[0 => 1, 1 => 2, 2 => 3], $data->all());

        $data = new LazyCollection(() ==> {
            yield 'a' => 1;
            yield 'b' => 2;
            yield 'c' => 3;
        });

        self::assertSame(
            dict[
                'a' => 1,
                'b' => 2,
                'c' => 3,
            ],
            $data->all(),
        );
    }

    public function testCanCreateCollectionFromNonGeneratorFunction(): void {
        $data = new LazyCollection(() ==> vec['laravel']);

        self::assertSame(dict[0 => 'laravel'], $data->all());
    }

    public function testDoesNotCreateCollectionFromGenerator(): void {
        $generateNumber = () ==> {
            yield 1;
        };

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> LazyCollection::make($generateNumber()),
        );
    }

    public function testEager(): void {
        $source = new Ref(vec[1, 2, 3, 4, 5]);

        $data = (
            new LazyCollection(() ==> {
                foreach ($source->value as $key => $value)
                    yield $key => $value;
            })
        )->eager();

        $source->value[] = 6;

        self::assertSame(dict(vec[1, 2, 3, 4, 5]), $data->all());
    }

    public function testRemember(): void {
        $source = new Ref(vec[1, 2, 3, 4]);

        $collection = (
            new LazyCollection(() ==> {
                foreach ($source->value as $key => $value)
                    yield $key => $value;
            })
        )->remember();

        self::assertSame(dict(vec[1, 2, 3, 4]), $collection->all());

        $source->value = vec[];

        self::assertSame(dict(vec[1, 2, 3, 4]), $collection->all());
    }

    public function testRememberWithTwoRunners(): void {
        $source = new Ref(vec[1, 2, 3, 4]);

        $collection = (
            new LazyCollection(() ==> {
                foreach ($source->value as $key => $value)
                    yield $key => $value;
            })
        )->remember();

        $a = $collection->getIterator();
        $b = $collection->getIterator();
        $a->next();
        $b->next();

        self::assertEquals(1, $a->current());
        self::assertEquals(1, $b->current());

        $b->next();

        self::assertEquals(1, $a->current());
        self::assertEquals(2, $b->current());

        $b->next();

        self::assertEquals(1, $a->current());
        self::assertEquals(3, $b->current());

        $a->next();

        self::assertEquals(2, $a->current());
        self::assertEquals(3, $b->current());

        $a->next();

        self::assertEquals(3, $a->current());
        self::assertEquals(3, $b->current());

        $a->next();

        self::assertEquals(4, $a->current());
        self::assertEquals(3, $b->current());

        $b->next();

        self::assertEquals(4, $a->current());
        self::assertEquals(4, $b->current());
    }

    public function testRememberWithDuplicateKeys(): void {
        $collection = (
            new LazyCollection(() ==> {
                yield 'key' => 1;
                yield 'key' => 2;
            })
        )->remember();

        $results = $collection->map(($value, $key) ==> tuple($key, $value))
            ->values()
            ->all();

        self::assertSame(
            dict[0 => tuple('key', 1), 1 => tuple('key', 2)],
            $results,
        );
    }

    public function testTakeUntilTimeout(): void {
        $timeout = \time() + 2;

        $timedOutWith = new Ref(vec[]);

        // The second item waits for the timeout.
        $results = LazyCollection::times(10, $i ==> $i)
            ->tapEach(($number, $_) ==> {
                if ($number !== 2) return;
                while (\time() < $timeout)
                    \usleep(10000);
            })
            ->takeUntilTimeout(
                new \DateTimeImmutable('@'.(string)$timeout),
                ($value, $key) ==> {
                    $timedOutWith->value = vec[$value, $key];
                },
            )
            ->all();

        self::assertSame(dict(vec[1, 2]), $results);
        self::assertSame(vec[2, 1], $timedOutWith->value);

        // A timeout that has passed gives no items.
        $results = LazyCollection::times(10, $i ==> $i)
            ->takeUntilTimeout(
                new \DateTimeImmutable('@'.(string)$timeout),
                ($value, $key) ==> {
                    $timedOutWith->value = vec[$value, $key];
                },
            )
            ->all();

        self::assertSame(dict[], $results);
        self::assertSame(vec[null, null], $timedOutWith->value);
    }

    public function testTapEach(): void {
        $data = LazyCollection::times(10, $i ==> $i);

        $tapped = new Ref(dict[]);

        $data = $data->tapEach(($value, $key) ==> {
            $tapped->value[$key] = $value;
        });

        self::assertEmpty($tapped->value);

        $data = $data->take(5)->all();

        self::assertSame(dict(vec[1, 2, 3, 4, 5]), $data);
        self::assertSame(dict(vec[1, 2, 3, 4, 5]), $tapped->value);
    }

    public function testThrottle(): void {
        $start = (float)\microtime(true);

        $data = LazyCollection::times(3, $i ==> $i)
            ->throttle(0.05)
            ->all();

        self::assertGreaterThan(0.14, (float)\microtime(true) - $start);
        self::assertSame(dict(vec[1, 2, 3]), $data);
    }

    public function testUniqueDoubleEnumeration(): void {
        $data = LazyCollection::times(2, $i ==> $i)->unique();

        $data->all();

        self::assertSame(dict(vec[1, 2]), $data->all());
    }

    public function testAfter(): void {
        $data = LazyCollection::make(vec<arraykey>[1, '2', 3, 4]);

        // Test finding item after value with non-strict comparison
        $result = $data->after(1);
        self::assertSame('2', $result);

        // Test with strict comparison
        $result = $data->after('2', true);
        self::assertSame(3, $result);
    }

    public function testBefore(): void {
        // Test finding item before value with non-strict comparison
        $data = LazyCollection::make(vec<arraykey>[1, 2, '3', 4]);
        $result = $data->before(2);
        self::assertSame(1, $result);

        // Test finding item before value with strict comparison
        $result = $data->before(4, true);
        self::assertSame('3', $result);
    }

    public function testShuffle(): void {
        $data = LazyCollection::make(vec[1, 2, 3, 4, 5]);
        $shuffled = $data->shuffle();

        self::assertCount(5, $shuffled);
        self::assertEquals(
            dict(vec[1, 2, 3, 4, 5]),
            $shuffled->sort()->values()->all(),
        );

        // Test shuffling associative array maintains key-value pairs
        $users = LazyCollection::make(dict[
            'first' => dict['name' => 'Taylor'],
            'second' => dict['name' => 'Jeffrey'],
        ]);
        $shuffled = $users->shuffle();

        self::assertCount(2, $shuffled);
        self::assertTrue(
            $shuffled->some(($user, $_) ==> $user['name'] === 'Taylor'),
        );
        self::assertTrue(
            $shuffled->some(($user, $_) ==> $user['name'] === 'Jeffrey'),
        );
    }

    public function testCollapseWithKeys(): void {
        $collection = LazyCollection::make(vec[
            dict['a' => 1, 'b' => 2],
            dict['c' => 3, 'd' => 4],
        ]);
        $collapsed = $collection->collapseWithKeys();

        self::assertEquals(
            dict['a' => 1, 'b' => 2, 'c' => 3, 'd' => 4],
            $collapsed->all(),
        );

        $collection = LazyCollection::make(vec<mixed>[
            dict['a' => 1],
            LazyCollection::make(dict['b' => 2]),
        ]);
        $collapsed = $collection->collapseWithKeys();

        self::assertEquals(dict['a' => 1, 'b' => 2], $collapsed->all());
    }

    public function testContainsOneItem(): void {
        $collection = LazyCollection::make(vec[5]);
        self::assertTrue($collection->containsOneItem());

        $emptyCollection = LazyCollection::make(vec[]);
        self::assertFalse($emptyCollection->containsOneItem());

        $multipleCollection = LazyCollection::make(vec[1, 2, 3]);
        self::assertFalse($multipleCollection->containsOneItem());
    }

    public function testContainsManyItems(): void {
        $emptyCollection = LazyCollection::make(vec[]);
        self::assertFalse($emptyCollection->containsManyItems());

        $singleCollection = LazyCollection::make(vec[1]);
        self::assertFalse($singleCollection->containsManyItems());

        $multipleCollection = LazyCollection::make(vec[1, 2]);
        self::assertTrue($multipleCollection->containsManyItems());

        $manyCollection = LazyCollection::make(vec[1, 2, 3]);
        self::assertTrue($manyCollection->containsManyItems());
    }

    public function testDoesntContain(): void {
        $collection = LazyCollection::make(vec[1, 2, 3, 4, 5]);

        self::assertTrue($collection->doesntContain(10));
        self::assertFalse($collection->doesntContain(3));

        $users = LazyCollection::make(vec[
            dict[
                'name' => 'Taylor',
                'role' => 'developer',
            ],
            dict[
                'name' => 'Jeffrey',
                'role' => 'designer',
            ],
        ]);

        self::assertTrue(
            $users->doesntContain(
                dict['name' => 'Adam', 'role' => 'developer'],
            ),
        );
        self::assertFalse(
            $users->doesntContain(
                dict['name' => 'Taylor', 'role' => 'developer'],
            ),
        );
    }

    public function testDot(): void {
        $collection = LazyCollection::make(dict[
            'foo' => dict[
                'bar' => 'baz',
            ],
            'user' => dict[
                'name' => 'Taylor',
                'profile' => dict[
                    'age' => 30,
                ],
            ],
            'users' => dict[
                0 => dict[
                    'name' => 'Taylor',
                ],
                1 => dict[
                    'name' => 'Jeffrey',
                ],
            ],
        ]);

        $dotted = $collection->dot();

        $expected = dict[
            'foo.bar' => 'baz',
            'user.name' => 'Taylor',
            'user.profile.age' => 30,
            'users.0.name' => 'Taylor',
            'users.1.name' => 'Jeffrey',
        ];

        self::assertEquals($expected, $dotted->all());
    }

    public function testWithHeartbeat(): void {
        $output = new Ref(vec[]);

        $numbers = LazyCollection::range(1, 3)
            ->withHeartbeat(0, () ==> {
                $output->value[] = 'beat';
            })
            ->tapEach(($number, $_) ==> {
                $output->value[] = $number;
            })
            ->all();

        self::assertEquals(dict(Vec\range(1, 3)), $numbers);
        self::assertSame(vec['beat', 1, 'beat', 2, 'beat', 3], $output->value);

        $output->value = vec[];

        LazyCollection::range(1, 3)
            ->withHeartbeat(3600, () ==> {
                $output->value[] = 'beat';
            })
            ->all();

        self::assertSame(vec[], $output->value);
    }

    public function testHasDoesNotCountDuplicateKeys(): void {
        $collection = new LazyCollection(() ==> {
            yield 'a' => 1;
            yield 'a' => 2;
            yield 'c' => 3;
        });

        self::assertFalse($collection->has('a', 'b'));
        self::assertFalse($collection->has(...vec['a', 'b']));
        self::assertTrue($collection->has('a'));
    }
}

<<__EntryPoint>>
async function laravel_support_lazy_collection_test(): Awaitable<void> {
    await (new SupportLazyCollectionTest())->run();
}
