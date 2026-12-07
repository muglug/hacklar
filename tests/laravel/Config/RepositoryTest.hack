namespace Hacklar\Test\Laravel\Config;

use namespace HH\Lib\{C, Regex};
use type Hacklar\Test\Laravel\{TestCase, TestCaseList};
use type Illuminate\Config\Repository;

/**
 * Port of laravel/framework tests/Config/RepositoryTest.php.
 *
 * ArrayAccess is called through offsetExists/offsetGet/offsetSet/
 * offsetUnset, as Hack only indexes Hack arrays with [].
 * Left out: testItIsMacroable — macros rely on __call.
 * Left out: testConstruct — an assertInstanceOf the type checker
 * guarantees.
 */
final class RepositoryTest extends TestCase {
    const dict<arraykey, mixed> CONFIG = dict[
        'foo' => 'bar',
        'bar' => 'baz',
        'baz' => 'bat',
        'null' => null,
        'boolean' => true,
        'integer' => 1,
        'float' => 1.1,
        'associate' => dict[
            'x' => 'xxx',
            'y' => 'yyy',
        ],
        'array' => vec[
            'aaa',
            'zzz',
        ],
        'x' => dict[
            'z' => 'zoo',
        ],
        'a.b' => 'c',
        'a' => dict[
            'b.c' => 'd',
        ],
    ];

    <<__Override>>
    public function tests(): TestCaseList {
        $tests = dict[
            'testGetValueWhenKeyContainDot' => () ==>
                $this->testGetValueWhenKeyContainDot(),
            'testGetBooleanValue' => () ==> $this->testGetBooleanValue(),
            'testGetNullValue' => () ==> $this->testGetNullValue(),
            'testHasIsTrue' => () ==> $this->testHasIsTrue(),
            'testHasIsFalse' => () ==> $this->testHasIsFalse(),
            'testGet' => () ==> $this->testGet(),
            'testGetWithArrayOfKeys' => () ==> $this->testGetWithArrayOfKeys(),
            'testGetMany' => () ==> $this->testGetMany(),
            'testGetWithDefault' => () ==> $this->testGetWithDefault(),
            'testSet' => () ==> $this->testSet(),
            'testSetArray' => () ==> $this->testSetArray(),
            'testPrepend' => () ==> $this->testPrepend(),
            'testPush' => () ==> $this->testPush(),
            'testPrependWithNewKey' => () ==> $this->testPrependWithNewKey(),
            'testPushWithNewKey' => () ==> $this->testPushWithNewKey(),
            'testAll' => () ==> $this->testAll(),
            'testOffsetExists' => () ==> $this->testOffsetExists(),
            'testOffsetGet' => () ==> $this->testOffsetGet(),
            'testOffsetSet' => () ==> $this->testOffsetSet(),
            'testOffsetUnset' => () ==> $this->testOffsetUnset(),
            'testItGetsAsString' => () ==> $this->testItGetsAsString(),
            'testItThrowsAnExceptionWhenTryingToGetNonStringValueAsString' =>
                () ==> $this
                    ->testItThrowsAnExceptionWhenTryingToGetNonStringValueAsString(),
            'testItGetsAsArray' => () ==> $this->testItGetsAsArray(),
            'testItThrowsAnExceptionWhenTryingToGetNonArrayValueAsArray' =>
                () ==> $this
                    ->testItThrowsAnExceptionWhenTryingToGetNonArrayValueAsArray(),
            'testItGetsAsCollection' => () ==> $this->testItGetsAsCollection(),
            'testItGetsAsBoolean' => () ==> $this->testItGetsAsBoolean(),
            'testItThrowsAnExceptionWhenTryingToGetNonBooleanValueAsBoolean' =>
                () ==> $this
                    ->testItThrowsAnExceptionWhenTryingToGetNonBooleanValueAsBoolean(),
            'testItGetsAsInteger' => () ==> $this->testItGetsAsInteger(),
            'testItThrowsAnExceptionWhenTryingToGetNonIntegerValueAsInteger' =>
                () ==> $this
                    ->testItThrowsAnExceptionWhenTryingToGetNonIntegerValueAsInteger(),
            'testItGetsAsFloat' => () ==> $this->testItGetsAsFloat(),
            'testItThrowsAnExceptionWhenTryingToGetNonFloatValueAsFloat' =>
                () ==> $this
                    ->testItThrowsAnExceptionWhenTryingToGetNonFloatValueAsFloat(),
        ];
        $list = vec[];
        foreach ($tests as $name => $test)
            $list[] = tuple((string)$name, async () ==> {
                $test();
            });
        return $list;
    }

    // Laravel's setUp, run fresh for each test.
    private function repository(): Repository {
        return new Repository(self::CONFIG);
    }

    // PHPUnit's expectException plus expectExceptionMessageMatches.
    private static function assertThrowsMatching(
        (function(): mixed) $callback,
        Regex\Pattern<shape(...)> $pattern,
    ): void {
        try {
            $callback();
        } catch (\InvalidArgumentException $error) {
            self::assertTrue(Regex\matches($error->getMessage(), $pattern));
            return;
        }
        self::fail(
            'Failed asserting that an InvalidArgumentException is thrown.',
        );
    }

    public function testGetValueWhenKeyContainDot(): void {
        $repository = $this->repository();
        self::assertSame('c', $repository->get('a.b'));
        self::assertNull($repository->get('a.b.c'));

        self::assertNull($repository->get('x.y.z'));
        self::assertNull($repository->get('.'));
    }

    public function testGetBooleanValue(): void {
        self::assertTrue($this->repository()->get('boolean'));
    }

    public function testGetNullValue(): void {
        self::assertNull($this->repository()->get('null'));
    }

    public function testHasIsTrue(): void {
        self::assertTrue($this->repository()->has('foo'));
    }

    public function testHasIsFalse(): void {
        self::assertFalse($this->repository()->has('not-exist'));
    }

    public function testGet(): void {
        self::assertSame('bar', $this->repository()->get('foo'));
    }

    public function testGetWithArrayOfKeys(): void {
        $repository = $this->repository();
        self::assertSame(
            dict['foo' => 'bar', 'bar' => 'baz', 'none' => null],
            $repository->get(vec['foo', 'bar', 'none']),
        );

        self::assertSame(
            dict[
                'x.y' => 'default',
                'x.z' => 'zoo',
                'bar' => 'baz',
                'baz' => 'bat',
            ],
            $repository->get(dict[
                'x.y' => 'default',
                'x.z' => 'default',
                'bar' => 'default',
                0 => 'baz',
            ]),
        );
    }

    public function testGetMany(): void {
        $repository = $this->repository();
        self::assertSame(
            dict['foo' => 'bar', 'bar' => 'baz', 'none' => null],
            $repository->getMany(vec['foo', 'bar', 'none']),
        );

        self::assertSame(
            dict[
                'x.y' => 'default',
                'x.z' => 'zoo',
                'bar' => 'baz',
                'baz' => 'bat',
            ],
            $repository->getMany(dict[
                'x.y' => 'default',
                'x.z' => 'default',
                'bar' => 'default',
                0 => 'baz',
            ]),
        );
    }

    public function testGetWithDefault(): void {
        self::assertSame(
            'default',
            $this->repository()->get('not-exist', 'default'),
        );
    }

    public function testSet(): void {
        $repository = $this->repository();
        $repository->set('key', 'value');
        self::assertSame('value', $repository->get('key'));
    }

    public function testSetArray(): void {
        $repository = $this->repository();
        $repository->set(dict[
            'key1' => 'value1',
            'key2' => 'value2',
            0 => 'key3',
            'key4' => dict[
                'foo' => 'bar',
                'bar' => dict['foo' => 'bar'],
            ],
        ]);
        self::assertSame('value1', $repository->get('key1'));
        self::assertSame('value2', $repository->get('key2'));
        self::assertNull($repository->get('key3'));
        self::assertSame('bar', $repository->get('key4.foo'));
        self::assertSame('bar', $repository->get('key4.bar.foo'));
        self::assertNull($repository->get('key5'));
    }

    public function testPrepend(): void {
        $repository = $this->repository();
        self::assertSame('aaa', $repository->get('array.0'));
        self::assertSame('zzz', $repository->get('array.1'));

        $repository->prepend('array', 'xxx');
        self::assertSame('xxx', $repository->get('array.0'));
        self::assertSame('aaa', $repository->get('array.1'));
        self::assertSame('zzz', $repository->get('array.2'));
        self::assertNull($repository->get('array.3'));
        self::assertSame(
            3,
            C\count($repository->get('array') as KeyedContainer<_, _>),
        );
    }

    public function testPush(): void {
        $repository = $this->repository();
        self::assertSame('aaa', $repository->get('array.0'));
        self::assertSame('zzz', $repository->get('array.1'));
        $repository->push('array', 'xxx');
        self::assertSame('aaa', $repository->get('array.0'));
        self::assertSame('zzz', $repository->get('array.1'));
        self::assertSame('xxx', $repository->get('array.2'));

        self::assertSame(
            3,
            C\count($repository->get('array') as KeyedContainer<_, _>),
        );
    }

    public function testPrependWithNewKey(): void {
        $repository = $this->repository();
        $repository->prepend('new_key', 'xxx');
        self::assertSame(vec['xxx'], $repository->get('new_key'));
    }

    public function testPushWithNewKey(): void {
        $repository = $this->repository();
        $repository->push('new_key', 'xxx');
        self::assertSame(vec['xxx'], $repository->get('new_key'));
    }

    public function testAll(): void {
        self::assertSame(self::CONFIG, $this->repository()->all());
    }

    public function testOffsetExists(): void {
        $repository = $this->repository();
        $repository->set(dict[
            'foo' => 'bar',
            'null_value' => null,
            'empty_string' => '',
            'numeric_value' => 123,
        ]);

        self::assertTrue($repository->offsetExists('foo'));
        self::assertFalse($repository->offsetExists('not-exist'));
        self::assertTrue($repository->offsetExists('null_value'));
        self::assertTrue($repository->offsetExists('empty_string'));
        self::assertTrue($repository->offsetExists('numeric_value'));
        self::assertFalse($repository->offsetExists(-1));
        self::assertFalse($repository->offsetExists('non_numeric'));
    }

    public function testOffsetGet(): void {
        $repository = $this->repository();
        self::assertNull($repository->offsetGet('not-exist'));
        self::assertSame('bar', $repository->offsetGet('foo'));
        self::assertSame(
            dict['x' => 'xxx', 'y' => 'yyy'],
            $repository->offsetGet('associate'),
        );
    }

    public function testOffsetSet(): void {
        $repository = $this->repository();
        self::assertNull($repository->offsetGet('key'));

        $repository->offsetSet('key', 'value');
        self::assertSame('value', $repository->offsetGet('key'));

        $repository->offsetSet('key', 'new_value');
        self::assertSame('new_value', $repository->offsetGet('key'));

        $repository->offsetSet('new_key', null);
        self::assertNull($repository->offsetGet('new_key'));

        $repository->offsetSet('', 'value');
        self::assertSame('value', $repository->offsetGet(''));

        $repository->offsetSet(123, '123');
        self::assertSame('123', $repository->offsetGet(123));
    }

    public function testOffsetUnset(): void {
        $repository = $this->repository();
        self::assertTrue(C\contains_key($repository->all(), 'associate'));
        self::assertSame(
            self::CONFIG['associate'] ?? null,
            $repository->get('associate'),
        );

        $repository->offsetUnset('associate');

        self::assertTrue(C\contains_key($repository->all(), 'associate'));
        self::assertNull($repository->get('associate'));
    }

    public function testItGetsAsString(): void {
        self::assertSame('c', $this->repository()->string('a.b'));
    }

    public function testItThrowsAnExceptionWhenTryingToGetNonStringValueAsString(
    ): void {
        $repository = $this->repository();
        self::assertThrowsMatching(
            () ==> $repository->string('a'),
            re'#^Configuration value for key \[a\] must be a string, (.*) given.#',
        );
    }

    public function testItGetsAsArray(): void {
        self::assertSame(
            vec['aaa', 'zzz'],
            $this->repository()->array('array'),
        );
    }

    public function testItThrowsAnExceptionWhenTryingToGetNonArrayValueAsArray(
    ): void {
        $repository = $this->repository();
        self::assertThrowsMatching(
            () ==> $repository->array('a.b'),
            re'#Configuration value for key \[a.b\] must be an array, (.*) given.#',
        );
    }

    public function testItGetsAsCollection(): void {
        $collection = $this->repository()->collection('array');

        self::assertSame(dict[0 => 'aaa', 1 => 'zzz'], $collection->toArray());
    }

    public function testItGetsAsBoolean(): void {
        self::assertTrue($this->repository()->boolean('boolean'));
    }

    public function testItThrowsAnExceptionWhenTryingToGetNonBooleanValueAsBoolean(
    ): void {
        $repository = $this->repository();
        self::assertThrowsMatching(
            () ==> $repository->boolean('a.b'),
            re'#Configuration value for key \[a.b\] must be a boolean, (.*) given.#',
        );
    }

    public function testItGetsAsInteger(): void {
        self::assertSame(1, $this->repository()->integer('integer'));
    }

    public function testItThrowsAnExceptionWhenTryingToGetNonIntegerValueAsInteger(
    ): void {
        $repository = $this->repository();
        self::assertThrowsMatching(
            () ==> $repository->integer('a.b'),
            re'#Configuration value for key \[a.b\] must be an integer, (.*) given.#',
        );
    }

    public function testItGetsAsFloat(): void {
        self::assertSame(1.1, $this->repository()->float('float'));
    }

    public function testItThrowsAnExceptionWhenTryingToGetNonFloatValueAsFloat(
    ): void {
        $repository = $this->repository();
        self::assertThrowsMatching(
            () ==> $repository->float('a.b'),
            re'#^Configuration value for key \[a.b\] must be a float, (.*) given.#',
        );
    }
}

<<__EntryPoint>>
async function laravel_config_repository_test(): Awaitable<void> {
    await (new RepositoryTest())->run();
}
