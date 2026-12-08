namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\Validator;

/**
 * Port of laravel/framework tests/Validation/ValidationInArrayKeysTest.php.
 */
final class ValidationInArrayKeysTest extends TestCase {
    public function testInArrayKeysValidation(): void {
        $trans = $this->getIlluminateArrayTranslator();

        // Test passes when array has at least one of the specified keys
        $v = new Validator(
            $trans,
            dict['foo' => dict['first_key' => 'bar', 'second_key' => 'baz']],
            dict['foo' => 'in_array_keys:first_key,third_key'],
        );
        self::assertTrue($v->passes());

        // Test passes when array has multiple of the specified keys
        $v = new Validator(
            $trans,
            dict['foo' => dict['first_key' => 'bar', 'second_key' => 'baz']],
            dict['foo' => 'in_array_keys:first_key,second_key'],
        );
        self::assertTrue($v->passes());

        // Test fails when array doesn't have any of the specified keys
        $v = new Validator(
            $trans,
            dict['foo' => dict['first_key' => 'bar', 'second_key' => 'baz']],
            dict['foo' => 'in_array_keys:third_key,fourth_key'],
        );
        self::assertTrue($v->fails());

        // Test fails when value is not an array
        $v = new Validator(
            $trans,
            dict['foo' => 'not-an-array'],
            dict['foo' => 'in_array_keys:first_key'],
        );
        self::assertTrue($v->fails());

        // Test fails when no keys are specified
        $v = new Validator(
            $trans,
            dict['foo' => dict['first_key' => 'bar']],
            dict['foo' => 'in_array_keys:'],
        );
        self::assertTrue($v->fails());
    }

    public function testInArrayKeysValidationWithNestedArrays(): void {
        $trans = $this->getIlluminateArrayTranslator();

        // Test passes with nested arrays
        $v = new Validator(
            $trans,
            dict[
                'foo' => dict[
                    'first_key' => dict['nested' => 'value'],
                    'second_key' => 'baz',
                ],
            ],
            dict['foo' => 'in_array_keys:first_key,third_key'],
        );
        self::assertTrue($v->passes());

        // Test with dot notation for nested arrays
        $v = new Validator(
            $trans,
            dict[
                'foo' => dict[
                    'first' => dict[
                        'nested_key' => 'value',
                    ],
                ],
            ],
            dict['foo.first' => 'in_array_keys:nested_key'],
        );
        self::assertTrue($v->passes());
    }

    public function testInArrayKeysValidationErrorMessage(): void {
        $trans = $this->getIlluminateArrayTranslator();
        $trans->addLines(
            dict[
                'validation.in_array_keys' =>
                    'The :attribute field must contain at least one of the following keys: :values.',
            ],
            'en',
        );

        $v = new Validator(
            $trans,
            dict['foo' => dict['wrong_key' => 'bar']],
            dict['foo' => 'in_array_keys:first_key,second_key'],
        );
        self::assertFalse($v->passes());
        self::assertSame(
            'The foo field must contain at least one of the following keys: first_key, second_key.',
            $v->messages()->first('foo'),
        );
    }

    protected function getIlluminateArrayTranslator(): Translator {
        return new Translator(new ArrayLoader(), 'en');
    }
}

<<__EntryPoint>>
async function laravel_validation_in_array_keys_test(): Awaitable<void> {
    await (new ValidationInArrayKeysTest())->run();
}
