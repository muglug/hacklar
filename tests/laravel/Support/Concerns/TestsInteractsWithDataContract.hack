namespace Hacklar\Test\Laravel\Support\Concerns;

use type HH\Lib\Ref;
use type Illuminate\Support\ValidatedInput;

/**
 * Port of laravel/framework tests/Support/Concerns/TestsInteractsWithDataContract.php
 * and the enums it includes from tests/Support/Fixtures/Enums.php.
 *
 * The factory returns HackCompat\Support\InteractsWithData, the trait's
 * API as an interface, as a trait is not a type in Hack.
 * Hack has no named arguments, so strict: true is passed positionally
 * after the method's own default, and PHP closures that ignore their
 * argument are written $_ ==> because Hack checks closure arity.
 * date() returns a DateTimeImmutable rather than a Carbon, interval() a
 * DateInterval rather than a CarbonInterval (dayz is d), uuid() and
 * ulid() normalised strings rather than Uuid and Ulid objects (so
 * equals() is a string comparison), and interval units are strings rather
 * than Carbon\Unit cases: the project has no Carbon, ramsey/uuid or
 * symfony/uid port to return.
 * str() and string() return a Stringable, as in Laravel; ->value() is
 * spelled ->toString().
 *
 * Left out: assertInstanceOf checks on Stringable, Collection,
 * CarbonInterval, UuidInterface and Ulid — the return types are checked
 * statically, and Carbon, ramsey/uuid and symfony/uid have no port.
 * Left out: TestEnum (a pure enum) cases in enum, enums and whenEnum —
 * Hack enums are always backed.
 */
trait TestsInteractsWithDataContract {
    require extends \Hacklar\Test\Laravel\TestCase;

    abstract protected static function arrayToDataFactory(
        dict<arraykey, mixed> $data,
    ): \HackCompat\Support\InteractsWithData;

    protected function assertDataExistsContract(): void {
        $data = static::arrayToDataFactory(
            dict['name' => 'Taylor', 'surname' => 'Otwell', 'age' => ''],
        );

        self::assertTrue($data->exists('name'));
        self::assertTrue($data->exists('age'));
        self::assertTrue($data->exists(vec['name', 'surname']));
        self::assertFalse($data->exists('votes'));
        self::assertFalse($data->exists(vec['name', 'votes']));
    }

    protected function assertDataExistsNestedContract(): void {
        $data = static::arrayToDataFactory(
            dict[
                'name' => 'Taylor',
                'foo' => dict['bar' => 'bar', 'baz' => ''],
            ],
        );

        self::assertTrue($data->exists('foo'));
        self::assertTrue($data->exists('foo.bar'));
        self::assertTrue($data->exists(vec['name', 'foo.baz']));
        self::assertFalse($data->exists(vec['name', 'foo.bax']));
    }

    protected function assertDataHasContract(): void {
        $data = static::arrayToDataFactory(
            dict['name' => 'Taylor', 'age' => '', 'city' => '   '],
        );
        self::assertTrue($data->has('name'));
        self::assertTrue($data->has('age'));
        self::assertTrue($data->has('city'));
        self::assertTrue($data->has(vec['name']));
        self::assertFalse($data->has('foo'));
        self::assertFalse($data->has(vec['foo']));
        self::assertFalse($data->has('name', 'email'));
        self::assertFalse($data->has(vec['name', 'email']));

        $data = static::arrayToDataFactory(
            dict['name' => 'Taylor', 'email' => 'foo'],
        );
        self::assertTrue($data->has('name', 'email'));
        self::assertTrue($data->has(vec['name', 'email']));

        $data = static::arrayToDataFactory(dict['foo' => vec['bar', 'bar']]);
        self::assertTrue($data->has('foo'));
    }

    protected function assertDataHasNestedContract(): void {
        $data = static::arrayToDataFactory(
            dict['foo' => dict['bar' => 'bar', 'baz' => '']],
        );

        self::assertTrue($data->has('foo'));
        self::assertTrue($data->has('foo.bar'));
        self::assertTrue($data->has('foo.baz'));
        self::assertFalse($data->has('foo.bax'));
        self::assertFalse($data->has(vec['foo.bar', 'foo.bax']));
    }

    protected function assertDataHasAnyContract(): void {
        $data = static::arrayToDataFactory(
            dict['name' => 'Taylor', 'age' => '', 'city' => '   '],
        );
        self::assertTrue($data->hasAny('name'));
        self::assertTrue($data->hasAny('age'));
        self::assertTrue($data->hasAny('city'));
        self::assertFalse($data->hasAny('foo'));
        self::assertTrue($data->hasAny('name', 'email'));
        self::assertTrue($data->hasAny(vec['name', 'email']));
        self::assertFalse($data->hasAny('surname', 'password'));
        self::assertFalse($data->hasAny(vec['surname', 'password']));
    }

    protected function assertDataHasAnyNestedContract(): void {
        $data = static::arrayToDataFactory(
            dict['foo' => dict['bar' => 'bar', 'baz' => '']],
        );

        self::assertTrue($data->hasAny('foo.bar'));
        self::assertTrue($data->hasAny('foo.baz'));
        self::assertFalse($data->hasAny('foo.bax'));
        self::assertTrue($data->hasAny(vec['foo.bax', 'foo.baz']));
        self::assertTrue($data->hasAny(vec['votes', 'foo']));
    }

    protected function assertDataWhenHasContract(): void {
        $data = static::arrayToDataFactory(
            dict['name' => 'Taylor', 'age' => '', 'city' => '   '],
        );

        $name = new Ref<mixed>(false);
        $age = new Ref<mixed>(false);
        $city = new Ref<mixed>(false);
        $foo = new Ref<mixed>(false);
        $bar = new Ref<mixed>(false);

        $data->whenHas('name', $value ==> {
            $name->value = $value;
        });

        $data->whenHas('age', $value ==> {
            $age->value = $value;
        });

        $data->whenHas('city', $value ==> {
            $city->value = $value;
        });

        $data->whenHas('foo', $_ ==> {
            $foo->value = 'test';
        });

        $data->whenHas(
            'bar',
            $_ ==> {
                $bar->value = 'test';
            },
            () ==> {
                $bar->value = true;
            },
        );

        self::assertSame('Taylor', $name->value);
        self::assertSame('', $age->value);
        self::assertSame('   ', $city->value);
        self::assertFalse($foo->value);
        self::assertTrue($bar->value);

        self::assertSame(
            'callback-Taylor',
            $data->whenHas('name', $value ==> 'callback-'.(string)$value),
        );
        self::assertSame($data, $data->whenHas('name', $_ ==> null));
        self::assertSame(
            $data,
            $data->whenHas('missing', $value ==> 'callback-'.(string)$value),
        );
        self::assertSame(
            'default',
            $data->whenHas(
                'missing',
                $value ==> 'callback-'.(string)$value,
                () ==> 'default',
            ),
        );
    }

    protected function assertDataWhenHasNestedContract(): void {
        $data = static::arrayToDataFactory(dict['foo' => dict['bar' => '']]);

        $foo = new Ref<mixed>(false);
        $bar = new Ref<mixed>(false);
        $baz = new Ref<mixed>(false);

        $data->whenHas('foo', $value ==> {
            $foo->value = $value;
        });

        $data->whenHas('foo.bar', $value ==> {
            $bar->value = $value;
        });

        $data->whenHas('foo.baz', $_ ==> {
            $baz->value = 'test';
        });

        self::assertEquals(dict['bar' => ''], $foo->value);
        self::assertSame('', $bar->value);
        self::assertFalse($baz->value);
    }

    protected function assertDataFilledContract(): void {
        $data = static::arrayToDataFactory(
            dict['name' => 'Taylor', 'age' => '', 'city' => '   '],
        );
        self::assertTrue($data->filled('name'));
        self::assertFalse($data->filled('age'));
        self::assertFalse($data->filled('city'));
        self::assertFalse($data->filled('foo'));
        self::assertFalse($data->filled('name', 'email'));
        self::assertFalse($data->filled(vec['name', 'email']));

        $data = static::arrayToDataFactory(
            dict['name' => 'Taylor', 'email' => 'foo'],
        );
        self::assertTrue($data->filled('name', 'email'));
        self::assertTrue($data->filled(vec['name', 'email']));

        $data = static::arrayToDataFactory(
            dict['zero' => '0', 'false' => false, 'whitespace' => '   '],
        );
        self::assertTrue($data->filled('zero'));
        self::assertTrue($data->filled('false'));
        self::assertFalse($data->filled('whitespace'));

        $data = static::arrayToDataFactory(dict['foo' => vec['bar', 'baz']]);
        self::assertTrue($data->filled('foo'));
    }

    protected function assertDataFilledNestedContract(): void {
        $data = static::arrayToDataFactory(dict[
            'name' => 'Taylor',
            'foo' => dict['bar' => '   ', 'baz' => '', 'bax' => 'bax'],
        ]);

        self::assertTrue($data->filled(vec['name', 'foo']));
        self::assertTrue($data->filled('foo.bax'));
        self::assertFalse($data->filled('foo.bar'));
        self::assertFalse($data->filled(vec['name', 'foo.baz']));
    }

    protected function assertDataIsNotFilledContract(): void {
        $data = static::arrayToDataFactory(dict[
            'name' => 'Taylor',
            'age' => '',
            'city' => '0',
            'whitespace' => '   ',
        ]);
        self::assertFalse($data->isNotFilled('name'));
        self::assertTrue($data->isNotFilled('age'));
        self::assertFalse($data->isNotFilled('city'));
        self::assertTrue($data->isNotFilled('whitespace'));
        self::assertTrue($data->isNotFilled('foo'));
        self::assertFalse($data->isNotFilled(vec['name', 'email']));
        self::assertFalse($data->isNotFilled('name', 'email'));
        self::assertTrue($data->isNotFilled(vec['foo', 'age']));
        self::assertTrue($data->isNotFilled(vec['age', 'whitespace']));
        self::assertTrue($data->isNotFilled('age', 'whitespace'));
        self::assertFalse($data->isNotFilled('age', 'city'));
    }

    protected function assertDataIsNotFilledNestedContract(): void {
        $data = static::arrayToDataFactory(
            dict['foo' => dict[0 => 'bar', 'baz' => '0', 'bax' => '']],
        );

        self::assertFalse($data->isNotFilled('foo'));
        self::assertFalse($data->isNotFilled('foo.baz'));
        self::assertTrue($data->isNotFilled('foo.bar'));
        self::assertTrue($data->isNotFilled('foo.bax'));
    }

    protected function assertDataAnyFilledContract(): void {
        $data = static::arrayToDataFactory(
            dict['name' => 'Taylor', 'age' => '', 'city' => '   '],
        );

        self::assertTrue($data->anyFilled(vec['name']));
        self::assertTrue($data->anyFilled('name'));

        self::assertFalse($data->anyFilled(vec['age']));
        self::assertFalse($data->anyFilled('age'));

        self::assertFalse($data->anyFilled(vec['foo']));
        self::assertFalse($data->anyFilled('foo'));

        self::assertTrue($data->anyFilled(vec['age', 'name']));
        self::assertTrue($data->anyFilled('age', 'name'));

        self::assertTrue($data->anyFilled(vec['foo', 'name']));
        self::assertTrue($data->anyFilled('foo', 'name'));

        self::assertFalse($data->anyFilled(vec['age', 'city']));
        self::assertFalse($data->anyFilled('age', 'city'));

        self::assertFalse($data->anyFilled(vec['foo', 'bar']));
        self::assertFalse($data->anyFilled('foo', 'bar'));
    }

    protected function assertDataAnyFilledNestedContract(): void {
        $data = static::arrayToDataFactory(
            dict['foo' => dict['bar' => '', 'baz' => 'baz']],
        );

        self::assertTrue($data->anyFilled('foo'));
        self::assertTrue($data->anyFilled(vec['foo.bar', 'foo.baz']));
        self::assertFalse($data->anyFilled('foo.bar'));
    }

    protected function assertDataWhenFilledContract(): void {
        $data = static::arrayToDataFactory(
            dict['name' => 'Taylor', 'age' => '', 'city' => '   '],
        );

        $name = new Ref<mixed>(false);
        $age = new Ref<mixed>(false);
        $city = new Ref<mixed>(false);
        $foo = new Ref<mixed>(false);
        $bar = new Ref<mixed>(false);

        $data->whenFilled('name', $value ==> {
            $name->value = $value;
        });

        $data->whenFilled('age', $_ ==> {
            $age->value = 'test';
        });

        $data->whenFilled('city', $_ ==> {
            $city->value = 'test';
        });

        $data->whenFilled('foo', $_ ==> {
            $foo->value = 'test';
        });

        $data->whenFilled(
            'bar',
            $_ ==> {
                $bar->value = 'test';
            },
            () ==> {
                $bar->value = true;
            },
        );

        self::assertSame('Taylor', $name->value);
        self::assertFalse($age->value);
        self::assertFalse($city->value);
        self::assertFalse($foo->value);
        self::assertTrue($bar->value);

        self::assertSame(
            'callback-Taylor',
            $data->whenFilled('name', $value ==> 'callback-'.(string)$value),
        );
        self::assertSame($data, $data->whenFilled('name', $_ ==> null));
        self::assertSame(
            $data,
            $data->whenFilled('age', $value ==> 'callback-'.(string)$value),
        );
        self::assertSame(
            'default',
            $data->whenFilled(
                'age',
                $value ==> 'callback-'.(string)$value,
                () ==> 'default',
            ),
        );
    }

    protected function assertDataWhenFilledNestedContract(): void {
        $data = static::arrayToDataFactory(
            dict['foo' => dict['bar' => '', 'baz' => 'baz']],
        );

        $foo = new Ref<mixed>(false);
        $bar = new Ref<mixed>(false);
        $baz = new Ref<mixed>(false);

        $data->whenFilled('foo', $value ==> {
            $foo->value = $value;
        });

        $data->whenFilled('foo.bar', $_ ==> {
            $bar->value = 'test';
        });

        $data->whenFilled('foo.baz', $value ==> {
            $baz->value = $value;
        });

        self::assertEquals(dict['bar' => '', 'baz' => 'baz'], $foo->value);
        self::assertFalse($bar->value);
        self::assertSame('baz', $baz->value);
    }

    protected function assertDataWhenEnumContract(): void {
        $data = static::arrayToDataFactory(
            dict['status' => 'A', 'invalid' => 'invalid', 'empty' => ''],
        );

        $status = new Ref<mixed>(false);
        $invalid = new Ref<mixed>(false);
        $empty = new Ref<mixed>(false);
        $emptyCase = new Ref<mixed>(false);
        $missing = new Ref<mixed>(false);
        $default = new Ref<mixed>(false);

        $data->whenEnum('status', TestStringBackedEnum::class, $value ==> {
            $status->value = $value;
        });

        $data->whenEnum('invalid', TestStringBackedEnum::class, $value ==> {
            $invalid->value = $value;
        });

        $data->whenEnum('empty', TestStringBackedEnum::class, $value ==> {
            $empty->value = $value;
        });

        $data->whenEnum(
            'empty',
            TestEmptyStringBackedEnum::class,
            $value ==> {
                $emptyCase->value = $value;
            },
        );

        $data->whenEnum(
            'missing',
            TestStringBackedEnum::class,
            $value ==> {
                $missing->value = $value;
            },
            () ==> {
                $default->value = true;
            },
        );

        self::assertSame(TestStringBackedEnum::A, $status->value);
        self::assertFalse($invalid->value);
        self::assertFalse($empty->value);
        self::assertFalse($emptyCase->value);
        self::assertFalse($missing->value);
        self::assertTrue($default->value);

        self::assertSame(
            'callback-A',
            $data->whenEnum(
                'status',
                TestStringBackedEnum::class,
                $value ==> 'callback-'.$value,
            ),
        );
        self::assertSame(
            $data,
            $data->whenEnum('status', TestStringBackedEnum::class, $_ ==> null),
        );
        self::assertSame(
            $data,
            $data->whenEnum(
                'missing',
                TestStringBackedEnum::class,
                $_ ==> 'callback',
            ),
        );
        self::assertSame(
            'default',
            $data->whenEnum(
                'missing',
                TestStringBackedEnum::class,
                $_ ==> 'callback',
                () ==> 'default',
            ),
        );
    }

    protected function assertDataMissingContract(): void {
        $data = static::arrayToDataFactory(
            dict['name' => 'Taylor', 'age' => '', 'city' => '   '],
        );
        self::assertFalse($data->missing('name'));
        self::assertFalse($data->missing('age'));
        self::assertFalse($data->missing('city'));
        self::assertTrue($data->missing('foo'));
        self::assertTrue($data->missing(vec['foo']));
        self::assertTrue($data->missing('name', 'email'));
        self::assertTrue($data->missing(vec['name', 'email']));

        $data = static::arrayToDataFactory(
            dict['name' => 'Taylor', 'email' => 'foo'],
        );
        self::assertFalse($data->missing('name', 'email'));
        self::assertFalse($data->missing(vec['name', 'email']));
    }

    protected function assertDataMissingNestedContract(): void {
        $data = static::arrayToDataFactory(
            dict['foo' => dict['bar' => 'bar', 'baz' => '']],
        );

        self::assertFalse($data->missing('foo'));
        self::assertFalse($data->missing('foo.bar'));
        self::assertFalse($data->missing('foo.baz'));
        self::assertTrue($data->missing('foo.bax'));
        self::assertTrue($data->missing(vec['foo.bar', 'foo.bax']));
    }

    protected function assertDataWhenMissingContract(): void {
        $data =
            static::arrayToDataFactory(dict['name' => 'Taylor', 'bar' => '']);

        $age = new Ref<mixed>(false);
        $city = new Ref<mixed>(false);
        $name = new Ref<mixed>(false);
        $bar = new Ref<mixed>(false);

        $data->whenMissing('age', $_ ==> {
            $age->value = '';
        });

        $data->whenMissing('city', $value ==> {
            $city->value = $value;
        });

        $data->whenMissing('name', $_ ==> {
            $name->value = 'test';
        });

        $data->whenMissing(
            'bar',
            $_ ==> {
                $bar->value = 'test';
            },
            () ==> {
                $bar->value = true;
            },
        );

        self::assertSame('', $age->value);
        self::assertNull($city->value);
        self::assertFalse($name->value);
        self::assertTrue($bar->value);

        self::assertSame(
            'callback',
            $data->whenMissing('missing', $_ ==> 'callback'),
        );
        self::assertSame($data, $data->whenMissing('missing', $_ ==> null));
        self::assertSame($data, $data->whenMissing('name', $_ ==> 'callback'));
        self::assertSame(
            'default',
            $data->whenMissing('name', $_ ==> 'callback', () ==> 'default'),
        );
    }

    protected function assertDataWhenMissingNestedContract(): void {
        $data = static::arrayToDataFactory(dict['foo' => dict['bar' => '']]);

        $foo = new Ref<mixed>(false);
        $bar = new Ref<mixed>(false);
        $baz = new Ref<mixed>(false);

        $data->whenMissing('foo', $_ ==> {
            $foo->value = 'test';
        });

        $data->whenMissing('foo.bar', $_ ==> {
            $bar->value = 'test';
        });

        $data->whenMissing('foo.baz', $_ ==> {
            $baz->value = true;
        });

        self::assertFalse($foo->value);
        self::assertFalse($bar->value);
        self::assertTrue($baz->value);
    }

    protected function assertDataStrContract(): void {
        $data = static::arrayToDataFactory(dict[
            'int' => 123,
            'str' => 'abc',
            'empty_str' => '',
        ]);

        self::assertSame('123', $data->str('int')->toString());
        self::assertSame('abc', $data->str('str')->toString());
        self::assertSame('', $data->str('empty_str')->toString());
        self::assertSame('', $data->str('unknown_key')->toString());
        self::assertSame(
            'default',
            $data->str('unknown_key', 'default')->toString(),
        );
    }

    protected function assertDataStringContract(): void {
        $data = static::arrayToDataFactory(dict[
            'int' => 123,
            'int_str' => '456',
            'float' => 123.456,
            'float_str' => '123.456',
            'float_str_zero' => '0.000',
            'str' => 'abc',
            'empty_str' => '',
        ]);

        self::assertSame('123', $data->string('int')->toString());
        self::assertSame('456', $data->string('int_str')->toString());
        self::assertSame('123.456', $data->string('float')->toString());
        self::assertSame('123.456', $data->string('float_str')->toString());
        self::assertSame('0.000', $data->string('float_str_zero')->toString());
        self::assertSame('abc', $data->string('str')->toString());
        self::assertSame('', $data->string('empty_str')->toString());
        self::assertSame('', $data->string('unknown_key')->toString());
        self::assertSame(
            'default',
            $data->string('unknown_key', 'default')->toString(),
        );
    }

    protected function assertDataStringStrictContract(): void {
        $data = static::arrayToDataFactory(dict[
            'int' => 123,
            'float' => 1.5,
            'str' => 'abc',
            'empty_str' => '',
            'array' => vec['a', 'b'],
        ]);

        self::assertSame(
            '123',
            $data->string('int', 'default', true)->toString(),
        );
        self::assertSame(
            '1.5',
            $data->string('float', 'default', true)->toString(),
        );
        self::assertSame(
            'abc',
            $data->string('str', 'default', true)->toString(),
        );
        self::assertSame(
            '',
            $data->string('empty_str', 'default', true)->toString(),
        );
        self::assertSame(
            'default',
            $data->string('array', 'default', true)->toString(),
        );
        self::assertSame(
            'default',
            $data->string('unknown_key', 'default', true)->toString(),
        );
        self::assertSame('', $data->string('array', null, true)->toString());

        self::assertSame('abc', $data->str('str', 'default', true)->toString());
        self::assertSame(
            'default',
            $data->str('array', 'default', true)->toString(),
        );

        self::assertSame(
            'default',
            $data->string('array', () ==> 'default', true)->toString(),
        );
    }

    protected function assertDataBooleanContract(): void {
        $data = static::arrayToDataFactory(dict[
            'with_trashed' => 'false',
            'download' => true,
            'checked' => 1,
            'unchecked' => '0',
            'with_on' => 'on',
            'with_off' => 'off',
            'with_yes' => 'yes',
            'with_no' => 'no',
            'with_true' => 'true',
        ]);

        self::assertTrue($data->boolean('checked'));
        self::assertTrue($data->boolean('download'));
        self::assertFalse($data->boolean('unchecked'));
        self::assertFalse($data->boolean('with_trashed'));
        self::assertTrue($data->boolean('with_on'));
        self::assertFalse($data->boolean('with_off'));
        self::assertTrue($data->boolean('with_yes'));
        self::assertFalse($data->boolean('with_no'));
        self::assertTrue($data->boolean('with_true'));
        self::assertFalse($data->boolean('some_undefined_key'));
        self::assertTrue($data->boolean('some_undefined_key', true));
    }

    protected function assertDataBooleanStrictContract(): void {
        $data = static::arrayToDataFactory(dict[
            'one' => '1',
            'true' => 'true',
            'on' => 'on',
            'yes' => 'yes',
            'raw_one' => 1,
            'zero' => '0',
            'false' => 'false',
            'off' => 'off',
            'no' => 'no',
            'raw_zero' => 0,
            'two' => '2',
            'maybe' => 'maybe',
            'empty_str' => '',
            'whitespace' => '   ',
            'array' => vec['1'],
        ]);

        self::assertTrue($data->boolean('one', null, true));
        self::assertTrue($data->boolean('true', null, true));
        self::assertTrue($data->boolean('on', null, true));
        self::assertTrue($data->boolean('yes', null, true));
        self::assertTrue($data->boolean('raw_one', null, true));
        self::assertFalse($data->boolean('zero', null, true));
        self::assertFalse($data->boolean('false', null, true));
        self::assertFalse($data->boolean('off', null, true));
        self::assertFalse($data->boolean('no', null, true));
        self::assertFalse($data->boolean('raw_zero', null, true));
        self::assertFalse($data->boolean('zero', true, true));

        self::assertNull($data->boolean('two', null, true));
        self::assertNull($data->boolean('maybe', null, true));
        self::assertNull($data->boolean('empty_str', null, true));
        self::assertNull($data->boolean('whitespace', null, true));
        self::assertNull($data->boolean('array', null, true));
        self::assertNull($data->boolean('unknown_key', null, true));
        self::assertTrue($data->boolean('maybe', true, true));
        self::assertFalse($data->boolean('maybe', false, true));

        self::assertTrue($data->boolean('maybe', () ==> true, true));
        self::assertTrue($data->boolean('empty_str', () ==> true, true));
    }

    protected function assertDataIntegerContract(): void {
        $data = static::arrayToDataFactory(dict[
            'int' => '123',
            'raw_int' => 456,
            'float' => '123.45',
            'zero_padded' => '078',
            'space_padded' => ' 901',
            'nan' => 'nan',
            'mixed' => '1ab',
            'underscore_notation' => '2_000',
        ]);

        self::assertSame(123, $data->integer('int'));
        self::assertSame(456, $data->integer('raw_int'));
        self::assertSame(123, $data->integer('float'));
        self::assertSame(78, $data->integer('zero_padded'));
        self::assertSame(901, $data->integer('space_padded'));
        self::assertSame(0, $data->integer('nan'));
        self::assertSame(1, $data->integer('mixed'));
        self::assertSame(2, $data->integer('underscore_notation'));
        self::assertSame(0, $data->integer('unknown_key'));
        self::assertSame(123456, $data->integer('unknown_key', 123456));
    }

    protected function assertDataIntegerStrictContract(): void {
        $data = static::arrayToDataFactory(dict[
            'int' => '123',
            'raw_int' => 456,
            'zero' => '0',
            'negative' => '-5',
            'signed' => '+5',
            'space_padded' => ' 901 ',
            'float' => '123.45',
            'whole_float' => '1.0',
            'zero_padded' => '078',
            'mixed' => '1ab',
            'underscore_notation' => '2_000',
            'scientific_notation' => '1e3',
            'nan' => 'nan',
            'empty_str' => '',
            'array' => vec['1'],
        ]);

        self::assertSame(123, $data->integer('int', null, true));
        self::assertSame(456, $data->integer('raw_int', null, true));
        self::assertSame(0, $data->integer('zero', 7, true));
        self::assertSame(-5, $data->integer('negative', null, true));
        self::assertSame(5, $data->integer('signed', null, true));
        self::assertSame(901, $data->integer('space_padded', null, true));

        self::assertNull($data->integer('float', null, true));
        self::assertNull($data->integer('whole_float', null, true));
        self::assertNull($data->integer('zero_padded', null, true));
        self::assertNull($data->integer('mixed', null, true));
        self::assertNull($data->integer('underscore_notation', null, true));
        self::assertNull($data->integer('scientific_notation', null, true));
        self::assertNull($data->integer('nan', null, true));
        self::assertNull($data->integer('empty_str', null, true));
        self::assertNull($data->integer('array', null, true));
        self::assertNull($data->integer('unknown_key', null, true));
        self::assertSame(7, $data->integer('mixed', 7, true));
        self::assertSame(0, $data->integer('mixed', 0, true));

        self::assertSame(7, $data->integer('mixed', () ==> 7, true));
    }

    protected function assertDataFloatContract(): void {
        $data = static::arrayToDataFactory(dict[
            'float' => '1.23',
            'raw_float' => 45.6,
            'int' => '123',
            'decimal_only' => '.6',
            'zero_padded' => '0.78',
            'space_padded' => ' 90.1',
            'nan' => 'nan',
            'mixed' => '1.ab',
            'scientific_notation' => '1e3',
        ]);

        self::assertSame(1.23, $data->float('float'));
        self::assertSame(45.6, $data->float('raw_float'));
        self::assertSame(123.0, $data->float('int'));
        self::assertSame(.6, $data->float('decimal_only'));
        self::assertSame(0.78, $data->float('zero_padded'));
        self::assertSame(90.1, $data->float('space_padded'));
        self::assertSame(0.0, $data->float('nan'));
        self::assertSame(1.0, $data->float('mixed'));
        self::assertSame(1e3, $data->float('scientific_notation'));
        self::assertSame(0.0, $data->float('unknown_key'));
        self::assertSame(123.456, $data->float('unknown_key', 123.456));
    }

    protected function assertDataFloatStrictContract(): void {
        $data = static::arrayToDataFactory(dict[
            'float' => '1.23',
            'raw_float' => 45.6,
            'int' => '123',
            'raw_int' => 5,
            'zero' => '0',
            'negative' => '-1.5',
            'decimal_only' => '.6',
            'space_padded' => ' 90.1 ',
            'scientific_notation' => '1e3',
            'nan' => 'nan',
            'infinity' => 'INF',
            'mixed' => '1.ab',
            'thousands' => '1,000',
            'empty_str' => '',
            'array' => vec['1.5'],
        ]);

        self::assertSame(1.23, $data->float('float', null, true));
        self::assertSame(45.6, $data->float('raw_float', null, true));
        self::assertSame(123.0, $data->float('int', null, true));
        self::assertSame(5.0, $data->float('raw_int', null, true));
        self::assertSame(0.0, $data->float('zero', 7.0, true));
        self::assertSame(-1.5, $data->float('negative', null, true));
        self::assertSame(.6, $data->float('decimal_only', null, true));
        self::assertSame(90.1, $data->float('space_padded', null, true));
        self::assertSame(1e3, $data->float('scientific_notation', null, true));

        self::assertNull($data->float('nan', null, true));
        self::assertNull($data->float('infinity', null, true));
        self::assertNull($data->float('mixed', null, true));
        self::assertNull($data->float('thousands', null, true));
        self::assertNull($data->float('empty_str', null, true));
        self::assertNull($data->float('array', null, true));
        self::assertNull($data->float('unknown_key', null, true));
        self::assertSame(7.5, $data->float('mixed', 7.5, true));
        self::assertSame(0.0, $data->float('mixed', 0.0, true));

        self::assertSame(7.5, $data->float('mixed', () ==> 7.5, true));
    }

    protected function assertDataBooleanStrictNativeValuesContract(): void {
        $data =
            static::arrayToDataFactory(dict['true' => true, 'false' => false]);

        self::assertSame(
            'default',
            $data->string('true', 'default', true)->toString(),
        );
        self::assertSame(
            'default',
            $data->string('false', 'default', true)->toString(),
        );
        self::assertNull($data->integer('true', null, true));
        self::assertNull($data->integer('false', null, true));
        self::assertNull($data->float('true', null, true));
        self::assertNull($data->float('false', null, true));
        self::assertTrue($data->boolean('true', null, true));
        self::assertFalse($data->boolean('false', null, true));
    }

    protected function assertDataClampContract(): void {
        $data = static::arrayToDataFactory(dict[
            'per_page' => 100,
            'float' => 9.24,
            'numeric_string' => '50',
            'empty' => '',
            'string' => 'string',
        ]);

        self::assertEquals(100, $data->clamp('per_page', 100, 101));
        self::assertEquals(10, $data->clamp('per_page', -10, 10));
        self::assertSame(25, $data->clamp('per_page_2', 25, 100, 1));
        self::assertEquals(100, $data->clamp('per_page', 1, 250, 99));
        self::assertSame(22.4, $data->clamp('per_page', 1.11, 22.4, 2));
        self::assertEquals(9.24, $data->clamp('float', 1, 10));
        self::assertEquals(50, $data->clamp('numeric_string', 1, 100));
        self::assertSame(15, $data->clamp('empty', 10, 100, 15));
        self::assertSame(15, $data->clamp('string', 10, 100, 15));
    }

    protected function assertDataDateContract(): void {
        $data = static::arrayToDataFactory(dict[
            'as_empty' => '',
            'as_datetime' => '20-01-01 16:30:25',
            'as_format' => '1577896225',
            'as_timezone' => '20-01-01 13:30:25',
            'as_date' => '2020-01-01',
            'as_time' => '16:30:25',
            'invalid' => 'invalid',
        ]);

        $current = new \DateTimeImmutable('2020-01-01 16:30:25');

        self::assertNull($data->date('as_empty'));
        self::assertNull($data->date('doesnt_exists'));

        self::assertSame(
            $current->getTimestamp(),
            $data->date('as_datetime')?->getTimestamp(),
        );
        self::assertSame(
            $current->format('Y-m-d H:i:s P'),
            $data->date('as_format', 'U')?->format('Y-m-d H:i:s P'),
        );
        self::assertSame(
            $current->getTimestamp(),
            $data->date('as_timezone', null, 'America/Santiago')
                ?->getTimestamp(),
        );

        self::assertSame(
            $current->format('Y-m-d'),
            $data->date('as_date')?->format('Y-m-d'),
        );
        self::assertSame(
            (new \DateTimeImmutable('16:30:25'))->format('Y-m-d H:i:s'),
            $data->date('as_time')?->format('Y-m-d H:i:s'),
        );

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $data->date('invalid'),
        );

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $data->date('as_datetime', 'invalid_format'),
        );
    }

    protected function assertDataIntervalContract(): void {
        $data = static::arrayToDataFactory(dict[
            'as_empty' => '',
            'as_iso' => 'P1Y2M3DT4H5M6S',
            'as_human' => '2 hours 30 minutes',
            'as_seconds' => '90',
            'as_minutes' => '45',
            'small_float' => '0.000053',
            'very_small' => '0.000001',
            'scientific' => '5.3E-5',
            'normal_float' => '1.5',
        ]);

        self::assertNull($data->interval('as_empty'));
        self::assertNull($data->interval('doesnt_exist'));

        $interval = $data->interval('as_iso') as nonnull;
        self::assertSame(1, $interval->y);
        self::assertSame(2, $interval->m);
        self::assertSame(3, $interval->d);
        self::assertSame(4, $interval->h);
        self::assertSame(5, $interval->i);
        self::assertSame(6, $interval->s);

        $interval = $data->interval('as_human') as nonnull;
        self::assertSame(2, $interval->h);
        self::assertSame(30, $interval->i);

        $interval = $data->interval('as_seconds', 'second') as nonnull;
        self::assertSame(90, $interval->s);

        self::assertSame(90, $data->interval('as_seconds', 'minute')?->i);
        self::assertSame(90, $data->interval('as_seconds', 'hour')?->h);
        self::assertSame(90, $data->interval('as_seconds', 'day')?->d);

        self::assertSame(45, $data->interval('as_minutes', 'minute')?->i);
        self::assertSame(45, $data->interval('as_minutes', 'second')?->s);

        // Small floats that PHP would render in scientific notation (e.g. 5.3E-5)
        self::assertTrue(
            $data->interval('small_float', 'millisecond') is nonnull,
        );
        self::assertTrue($data->interval('very_small', 'second') is nonnull);
        self::assertTrue(
            $data->interval('scientific', 'millisecond') is nonnull,
        );
        self::assertSame(1, $data->interval('normal_float', 'hour')?->h);
    }

    protected function assertDataUuidContract(): void {
        $data = static::arrayToDataFactory(dict[
            'as_empty' => '',
            'as_uuid' => 'a0a2a2d2-0b87-4a18-83f2-2529882be2de',
            'as_uppercase' => 'A0A2A2D2-0B87-4A18-83F2-2529882BE2DE',
            'invalid' => 'invalid',
        ]);

        self::assertNull($data->uuid('as_empty'));
        self::assertNull($data->uuid('doesnt_exist'));

        $uuid = $data->uuid('as_uuid');
        self::assertSame('a0a2a2d2-0b87-4a18-83f2-2529882be2de', $uuid);

        self::assertSame($uuid, $data->uuid('as_uppercase'));

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $data->uuid('invalid'),
        );
    }

    protected function assertDataUlidContract(): void {
        $data = static::arrayToDataFactory(dict[
            'as_empty' => '',
            'as_ulid' => '01ARZ3NDEKTSV4RRFFQ69G5FAV',
            'as_lowercase' => '01arz3ndektsv4rrffq69g5fav',
            'as_uuid' => 'a0a2a2d2-0b87-4a18-83f2-2529882be2de',
            'invalid' => 'invalid',
        ]);

        self::assertNull($data->ulid('as_empty'));
        self::assertNull($data->ulid('doesnt_exist'));

        $ulid = $data->ulid('as_ulid');
        self::assertSame('01ARZ3NDEKTSV4RRFFQ69G5FAV', $ulid);

        self::assertSame($ulid, $data->ulid('as_lowercase'));

        foreach (vec['invalid', 'as_uuid'] as $key) {
            self::assertThrows(
                \InvalidArgumentException::class,
                () ==> $data->ulid($key),
            );
        }
    }

    protected function assertDataEnumContract(): void {
        $data = static::arrayToDataFactory(dict[
            'valid_enum_value' => 'A',
            'invalid_enum_value' => 'invalid',
            'empty_value' => '',
            'minus_1' => '-1',
            'zero' => '0',
            'plus_1' => 1,
            'doesnt_exist' => '-1024',
        ]);

        self::assertNull(
            $data->enum('missing_key', TestStringBackedEnum::class),
        );

        self::assertSame(
            TestStringBackedEnum::A,
            $data->enum('valid_enum_value', TestStringBackedEnum::class),
        );

        self::assertNull(
            $data->enum('invalid_enum_value', TestStringBackedEnum::class),
        );
        self::assertNull(
            $data->enum('empty_value', TestStringBackedEnum::class),
        );
        self::assertNull(
            $data->enum('empty_value', TestEmptyStringBackedEnum::class),
        );

        self::assertSame(
            TestStringBackedEnum::B,
            $data->enum(
                'invalid_enum_value',
                TestStringBackedEnum::class,
                TestStringBackedEnum::B,
            ),
        );
        self::assertSame(
            TestStringBackedEnum::B,
            $data->enum(
                'missing_key',
                TestStringBackedEnum::class,
                TestStringBackedEnum::B,
            ),
        );
        self::assertSame(
            TestStringBackedEnum::B,
            $data->enum(
                'missing_key',
                TestStringBackedEnum::class,
                () ==> TestStringBackedEnum::B,
            ),
        );

        self::assertSame(
            TestIntegerBackedEnum::minus_1,
            $data->enum('minus_1', TestIntegerBackedEnum::class),
        );
        self::assertSame(
            TestIntegerBackedEnum::zero,
            $data->enum('zero', TestIntegerBackedEnum::class),
        );
        self::assertSame(
            TestIntegerBackedEnum::plus_1,
            $data->enum('plus_1', TestIntegerBackedEnum::class),
        );
        self::assertNull(
            $data->enum('doesnt_exist', TestIntegerBackedEnum::class),
        );
    }

    protected function assertDataEnumNestedContract(): void {
        $data = static::arrayToDataFactory(dict[
            'string' => dict['a' => 'A', 'zero' => '0'],
        ]);

        self::assertSame(
            TestStringBackedEnum::A,
            $data->enum('string.a', TestStringBackedEnum::class),
        );
        self::assertSame(
            TestIntegerBackedEnum::zero,
            $data->enum('string.zero', TestIntegerBackedEnum::class),
        );
        self::assertNull(
            $data->enum('string.missing', TestStringBackedEnum::class),
        );
    }

    protected function assertDataEnumsContract(): void {
        $data = static::arrayToDataFactory(dict[
            'valid_enum_values' => vec['A', 'B'],
            'mixed_enum_values' => vec['A', 'invalid'],
            'invalid_enum_values' => vec['invalid', 'invalid'],
            'single_value' => 'B',
            'integer_values' => vec['-1', '0', '1'],
            'empty_value' => '',
        ]);

        self::assertSame(
            dict[],
            $data->enums('missing_key', TestStringBackedEnum::class),
        );

        self::assertSame(
            dict[0 => TestStringBackedEnum::A, 1 => TestStringBackedEnum::B],
            $data->enums('valid_enum_values', TestStringBackedEnum::class),
        );
        self::assertSame(
            dict[0 => TestStringBackedEnum::A],
            $data->enums('mixed_enum_values', TestStringBackedEnum::class),
        );
        self::assertSame(
            dict[],
            $data->enums('invalid_enum_values', TestStringBackedEnum::class),
        );
        self::assertSame(
            dict[0 => TestStringBackedEnum::B],
            $data->enums('single_value', TestStringBackedEnum::class),
        );
        self::assertSame(
            dict[],
            $data->enums('empty_value', TestEmptyStringBackedEnum::class),
        );

        self::assertSame(
            dict[
                0 => TestIntegerBackedEnum::minus_1,
                1 => TestIntegerBackedEnum::zero,
                2 => TestIntegerBackedEnum::plus_1,
            ],
            $data->enums('integer_values', TestIntegerBackedEnum::class),
        );
    }

    protected function assertDataArrayContract(): void {
        $data = static::arrayToDataFactory(dict[
            'users' => vec['1', '2', '3'],
            'roles' => vec['4', '5', '6'],
            'email' => 'test@example.com',
        ]);

        self::assertSame(
            dict[0 => '1', 1 => '2', 2 => '3'],
            $data->array('users'),
        );
        self::assertSame(dict[0 => 'test@example.com'], $data->array('email'));
        self::assertSame(dict[], $data->array('missing'));
        self::assertSame(dict[], $data->array(vec['missing']));
        self::assertEquals(
            dict['roles' => vec['4', '5', '6']],
            $data->array(vec['roles']),
        );
        self::assertEquals(
            dict['users' => vec['1', '2', '3'], 'email' => 'test@example.com'],
            $data->array(vec['users', 'email']),
        );
        self::assertEquals(
            dict[
                'users' => vec['1', '2', '3'],
                'roles' => vec['4', '5', '6'],
                'email' => 'test@example.com',
            ],
            $data->array(),
        );

        self::assertSame(dict[], static::arrayToDataFactory(dict[])->array());
    }

    protected function assertDataArrayArrayableContract(): void {
        self::assertSame(
            dict[0 => 1, 1 => 2],
            static::arrayToDataFactory(
                dict['users' => new \Illuminate\Support\Collection(vec[1, 2])],
            )->array('users'),
        );
    }

    protected function assertDataCollectContract(): void {
        $data = static::arrayToDataFactory(dict[
            'users' => vec['1', '2', '3'],
            'roles' => vec['4', '5', '6'],
            'email' => 'test@example.com',
        ]);

        self::assertSame(
            dict[0 => '1', 1 => '2', 2 => '3'],
            $data->collect('users')->all(),
        );
        self::assertSame(
            dict[0 => 'test@example.com'],
            $data->collect('email')->all(),
        );
        self::assertTrue($data->collect('missing')->isEmpty());
        self::assertTrue($data->collect(vec['missing'])->isEmpty());
        self::assertEquals(
            dict['roles' => vec['4', '5', '6']],
            $data->collect(vec['roles'])->all(),
        );
        self::assertEquals(
            dict['users' => vec['1', '2', '3'], 'email' => 'test@example.com'],
            $data->collect(vec['users', 'email'])->all(),
        );
        self::assertEquals(
            dict[
                'users' => vec['1', '2', '3'],
                'roles' => vec['4', '5', '6'],
                'email' => 'test@example.com',
            ],
            $data->collect()->all(),
        );

        self::assertTrue(
            static::arrayToDataFactory(dict[])->collect()->isEmpty(),
        );
    }

    protected function assertDataCollectNestedContract(): void {
        $data = static::arrayToDataFactory(dict[
            'authors' => dict[
                'taylor' => dict['products' => vec['forge', 'vapor', 'spark']],
            ],
        ]);

        self::assertSame(
            dict[0 => 'forge', 1 => 'vapor', 2 => 'spark'],
            $data->collect('authors.taylor.products')->all(),
        );
    }

    protected function assertDataOnlyContract(): void {
        $data = static::arrayToDataFactory(
            dict[
                'name' => 'Taylor',
                'age' => '',
                'email' => 'taylor@laravel.com',
            ],
        );

        self::assertEquals(dict['name' => 'Taylor'], $data->only('name'));
        self::assertEquals(
            dict['name' => 'Taylor', 'age' => ''],
            $data->only('name', 'age', 'missing'),
        );
        self::assertEquals(
            dict['name' => 'Taylor', 'age' => ''],
            $data->only(vec['name', 'age', 'missing']),
        );
        self::assertSame(dict[], $data->only('missing'));
    }

    protected function assertDataOnlyNestedContract(): void {
        $data = static::arrayToDataFactory(dict[
            'name' => 'Taylor',
            'developer' => dict['name' => 'Taylor', 'age' => ''],
        ]);

        self::assertEquals(
            dict['developer' => dict['name' => 'Taylor']],
            $data->only('developer.name', 'developer.skills'),
        );
        self::assertEquals(
            dict['developer' => dict['age' => '']],
            $data->only('developer.age'),
        );
        self::assertEquals(
            dict[
                'name' => 'Taylor',
                'developer' => dict['name' => 'Taylor', 'age' => ''],
            ],
            $data->only('name', 'developer'),
        );
        self::assertSame(dict[], $data->only('developer.skills'));
    }

    protected function assertDataExceptContract(): void {
        $data =
            static::arrayToDataFactory(dict['name' => 'Taylor', 'age' => '25']);

        self::assertEquals(dict['name' => 'Taylor'], $data->except('age'));
        self::assertEquals(
            dict['name' => 'Taylor', 'age' => '25'],
            $data->except('missing'),
        );
        self::assertSame(dict[], $data->except('age', 'name'));
        self::assertSame(dict[], $data->except(vec['age', 'name']));
    }

    protected function assertDataExceptNestedContract(): void {
        $data = static::arrayToDataFactory(dict[
            'name' => 'Taylor',
            'developer' => dict['name' => 'Taylor', 'age' => ''],
        ]);

        self::assertEquals(
            dict['name' => 'Taylor', 'developer' => dict['name' => 'Taylor']],
            $data->except('developer.age'),
        );
        self::assertEquals(
            dict['developer' => dict['age' => '']],
            $data->except('name', 'developer.name'),
        );
    }

    protected function assertDataNullValuesContract(): void {
        $data = static::arrayToDataFactory(
            dict['name' => 'Taylor', 'city' => null],
        );

        self::assertTrue($data->exists('city'));
        self::assertTrue($data->has('city'));
        self::assertTrue($data->has('name', 'city'));
        self::assertTrue($data->hasAny('city'));
        self::assertFalse($data->missing('city'));

        self::assertFalse($data->filled('city'));
        self::assertTrue($data->isNotFilled('city'));
        self::assertFalse($data->anyFilled('city'));
        self::assertTrue($data->anyFilled('city', 'name'));

        $city = new Ref<mixed>(false);
        $missing = new Ref<mixed>(false);
        $filled = new Ref<mixed>(false);

        $data->whenHas('city', $value ==> {
            $city->value = $value;
        });

        $data->whenMissing('city', $_ ==> {
            $missing->value = true;
        });

        $data->whenFilled('city', $_ ==> {
            $filled->value = true;
        });

        self::assertNull($city->value);
        self::assertFalse($missing->value);
        self::assertFalse($filled->value);

        self::assertSame('', $data->string('city')->toString());
        self::assertFalse($data->boolean('city'));
        self::assertSame(0, $data->integer('city'));
        self::assertSame(0.0, $data->float('city'));
        self::assertSame(15, $data->clamp('city', 10, 100, 15));
        self::assertNull($data->date('city'));
        self::assertNull($data->interval('city'));
        self::assertNull($data->enum('city', TestStringBackedEnum::class));
        self::assertSame(
            dict[],
            $data->enums('city', TestStringBackedEnum::class),
        );
    }

    protected function assertDataNullValuesIgnoreDefaultsContract(): void {
        $data = static::arrayToDataFactory(dict['city' => null]);

        self::assertSame('', $data->string('city', 'default')->toString());
        self::assertFalse($data->boolean('city', true));
        self::assertSame(0, $data->integer('city', 123456));
        self::assertSame(0.0, $data->float('city', 123.456));
    }

    protected function assertDataNestedNullValuesContract(): void {
        $data = static::arrayToDataFactory(
            dict['name' => 'Taylor', 'foo' => dict['bar' => null]],
        );

        self::assertTrue($data->exists('foo.bar'));
        self::assertTrue($data->has('foo.bar'));
        self::assertTrue($data->hasAny('foo.bar'));
        self::assertFalse($data->missing('foo.bar'));
        self::assertTrue($data->filled('foo'));
        self::assertFalse($data->filled('foo.bar'));
        self::assertTrue($data->isNotFilled('foo.bar'));

        $bar = new Ref<mixed>(false);

        $data->whenHas('foo.bar', $value ==> {
            $bar->value = $value;
        });

        self::assertNull($bar->value);
        self::assertSame(
            dict['foo' => dict['bar' => null]],
            $data->only('foo.bar'),
        );
        self::assertSame(
            dict['name' => 'Taylor', 'foo' => dict['bar' => null]],
            $data->only('name', 'foo.bar', 'foo.baz'),
        );
        self::assertSame(
            dict['foo' => dict['bar' => null]],
            $data->except('name'),
        );
    }
}

enum TestStringBackedEnum: string {
    A = 'A';
    B = 'B';
}

enum TestIntegerBackedEnum: int {
    minus_1 = -1;
    zero = 0;
    plus_1 = 1;
}

enum TestEmptyStringBackedEnum: string {
    Empty = '';
}
