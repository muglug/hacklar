namespace Hacklar\Test\Laravel\Integration\Validation\Rules;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Validation\Validator;
use type Illuminate\Validation\Rules\Password;

/**
 * Port of laravel/framework tests/Integration/Validation/Rules/PasswordValidationTest.php.
 *
 * Validator::make() is a Validator with the default (English) translator,
 * and the TestWith rows are a data provider. Password::default()->min(n),
 * whose min() is static, is Password::min(n).
 */
final class PasswordValidationTest extends TestCase {
    public function attributes(): vec<(string)> {
        return vec[tuple('0'), tuple('.'), tuple('*'), tuple('__asterisk__')];
    }

    <<DataProvider('attributes')>>
    public function test_it_can_validate_attribute_as_array(
        string $attribute,
    ): void {
        $validator = new Validator(
            null,
            dict['passwords' => dict[$attribute => 'secret']],
            dict['passwords.*' => vec['required', Password::min(6)]],
        );

        self::assertTrue($validator->passes());
    }

    <<DataProvider('attributes')>>
    public function test_it_can_validate_attribute_as_array_when_validation_should_fails(
        string $attribute,
    ): void {
        $validator = new Validator(
            null,
            dict['passwords' => dict[$attribute => 'secret']],
            dict['passwords.*' => vec['required', Password::min(8)]],
        );

        self::assertFalse($validator->passes());

        self::assertSame(
            vec[
                Str\format(
                    'The passwords.%s field must be at least 8 characters.',
                    Str\replace($attribute, '_', ' '),
                ),
            ],
            $validator->messages()->all(),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_validation_rules_password_validation_test(
): Awaitable<void> {
    await (new PasswordValidationTest())->run();
}
