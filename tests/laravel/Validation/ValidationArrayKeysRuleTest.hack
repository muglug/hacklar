namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\Collection;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, Validator};

/**
 * Port of laravel/framework tests/Validation/ValidationArrayKeysRuleTest.php.
 *
 * Laravel's (object) casts are a named object with a public property.
 * Left out: the unbacked ArrayKeys enum case, as Hack has no unbacked
 * enums (the backed enum case is kept).
 */
final class ValidationArrayKeysRuleTest extends TestCase {
    public function testItCorrectlyFormatsAStringVersionOfTheRule(): void {
        $rule = Rule::arrayKeys('key_1', 'key_2', 'key_3');

        self::assertSame('array_keys:key_1,key_2,key_3', $rule->__toString());

        $rule = Rule::arrayKeys(vec['key_1', 'key_2', 'key_3']);

        self::assertSame('array_keys:key_1,key_2,key_3', $rule->__toString());

        $rule = Rule::arrayKeys(new Collection(vec['key_1', 'key_2', 'key_3']));

        self::assertSame('array_keys:key_1,key_2,key_3', $rule->__toString());

        $rule = Rule::arrayKeys(vec[
            ValidationArrayKeysBacked::key_1,
            ValidationArrayKeysBacked::key_2,
            ValidationArrayKeysBacked::key_3,
        ]);

        self::assertSame('array_keys:key_1,key_2,key_3', $rule->__toString());

        $rule = Rule::arrayKeys(vec[1, 2, 3]);

        self::assertSame('array_keys:1,2,3', $rule->__toString());
    }

    public function testArrayKeysValidation(): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator(
            $trans,
            dict['foo' => dict['key_1' => 'bar', 'key_3' => 'baz']],
            dict['foo' => Rule::arrayKeys(vec['key_1', 'key_2'])],
        );
        self::assertTrue($v->fails());

        $v = new Validator(
            $trans,
            dict['foo' => vec['bar', 'baz']],
            dict['foo' => Rule::arrayKeys(vec['key_1'])],
        );
        self::assertTrue($v->fails());

        $v = new Validator(
            $trans,
            dict['foo' => 'not an array'],
            dict['foo' => Rule::arrayKeys(vec['key_1'])],
        );
        self::assertTrue($v->fails());

        $v = new Validator(
            $trans,
            dict['foo' => new ValidationArrayKeysRuleTestObject('bar')],
            dict['foo' => Rule::arrayKeys(vec['key_1'])],
        );
        self::assertTrue($v->fails());

        $v = new Validator(
            $trans,
            dict['foo' => dict['key_1' => 'bar', 'key_2' => '']],
            dict['foo' => Rule::arrayKeys(vec['key_1', 'key_2'])],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['foo' => dict['key_1' => 'bar']],
            dict['foo' => Rule::arrayKeys(vec['key_1', 'key_2'])],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['foo' => dict['key_1' => vec[]]],
            dict['foo' => Rule::arrayKeys(vec['key_1'])],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['foo' => vec[]],
            dict['foo' => Rule::arrayKeys(vec['key_1', 'key_2'])],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['foo' => vec['bar', 'baz']],
            dict['foo' => Rule::arrayKeys(vec[0, 1])],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['foo' => dict['key_1' => 'bar']],
            dict['foo' => Rule::arrayKeys(vec['key_1'])->__toString()],
        );
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['foo' => null],
            dict['foo' => vec['nullable', Rule::arrayKeys(vec['key_1'])]],
        );
        self::assertTrue($v->passes());
    }

    public function testArrayKeysValidationRequiresAtLeastOneKey(): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator(
            $trans,
            dict['foo' => dict['key_1' => 'bar']],
            dict['foo' => 'array_keys'],
        );

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $v->passes(),
            'Validation rule array_keys requires at least 1 parameters.',
        );
    }

    public function testArrayKeysValidationErrorMessage(): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $trans->addLines(
            dict[
                'validation.array_keys' =>
                    'The :attribute field must only contain the following keys: :values.',
            ],
            'en',
        );

        $v = new Validator(
            $trans,
            dict['foo' => dict['key_1' => 'bar', 'key_3' => 'baz']],
            dict['foo' => Rule::arrayKeys(vec['key_1', 'key_2'])],
        );

        self::assertTrue($v->fails());
        self::assertSame(
            'The foo field must only contain the following keys: key_1, key_2.',
            $v->messages()->first('foo'),
        );
        self::assertSame(
            dict['ArrayKeys' => vec['key_1', 'key_2']],
            $v->failed()['foo'] ?? null,
        );
    }

    public function testArrayKeysValidationErrorMessageCanReferenceTheUnexpectedKeys(
    ): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator(
            $trans,
            dict[
                'foo' =>
                    dict['key_3' => 'bar', 'key_1' => 'baz', 'key_4' => 'qux'],
            ],
            dict['foo' => Rule::arrayKeys(vec['key_1', 'key_2'])],
            dict[
                'foo.array_keys' =>
                    'The :attribute field does not accept :unexpected. Accepted keys: :values.',
            ],
        );

        self::assertTrue($v->fails());
        self::assertSame(
            'The foo field does not accept key_3, key_4. Accepted keys: key_1, key_2.',
            $v->messages()->first('foo'),
        );
    }

    public function testUnexpectedKeysArePlaceholderSafeAndEmptyForNonArrays(
    ): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator(
            $trans,
            dict[
                'foo' =>
                    dict['key_1' => 'a', ':values' => 'b', ':attribute' => 'c'],
            ],
            dict['foo' => Rule::arrayKeys(vec['key_1'])],
            dict[
                'foo.array_keys' =>
                    'Unexpected keys: :unexpected. Accepted: :values.',
            ],
        );

        self::assertTrue($v->fails());
        self::assertSame(
            'Unexpected keys: :values, :attribute. Accepted: key_1.',
            $v->messages()->first('foo'),
        );

        $v = new Validator(
            $trans,
            dict['foo' => 'not an array'],
            dict['foo' => Rule::arrayKeys(vec['key_1'])],
            dict['foo.array_keys' => 'Unexpected keys: :unexpected.'],
        );

        self::assertTrue($v->fails());
        self::assertSame('Unexpected keys: .', $v->messages()->first('foo'));
    }
}

// Laravel's (object) ['key_1' => 'bar'].
final class ValidationArrayKeysRuleTestObject {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] What the (object) cast holds. */
        public string $key_1,
    ) {}
}

<<__EntryPoint>>
async function laravel_validation_array_keys_rule_test(): Awaitable<void> {
    await (new ValidationArrayKeysRuleTest())->run();
}
