namespace Hacklar\Test\Laravel\Integration\Validation\Rules;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Validation\Validator;
use type Illuminate\Validation\Rules\Email;

/**
 * Port of laravel/framework tests/Integration/Validation/Rules/EmailValidationTest.php.
 *
 * Validator::make() is a Validator with the default (English) translator,
 * and the TestWith rows are a data provider. __('validation.email') is the
 * English line, with the attribute's underscores shown as spaces.
 */
final class EmailValidationTest extends TestCase {
    public function attributes(): vec<(string)> {
        return vec[tuple('0'), tuple('.'), tuple('*'), tuple('__asterisk__')];
    }

    <<DataProvider('attributes')>>
    public function test_it_can_validate_attribute_as_array(
        string $attribute,
    ): void {
        $validator = new Validator(
            null,
            dict['emails' => dict[$attribute => 'taylor@laravel.com']],
            dict[
                'emails.*' => vec['required', Email::default()->rfcCompliant()],
            ],
        );

        self::assertTrue($validator->passes());
    }

    <<DataProvider('attributes')>>
    public function test_it_can_validate_attribute_as_array_when_validation_should_fails(
        string $attribute,
    ): void {
        $validator = new Validator(
            null,
            dict['emails' => dict[$attribute => 'taylor[at]laravel.com']],
            dict[
                'emails.*' => vec['required', Email::default()->rfcCompliant()],
            ],
        );

        self::assertFalse($validator->passes());

        self::assertSame(
            vec[
                Str\format(
                    'The emails.%s field must be a valid email address.',
                    Str\replace($attribute, '_', ' '),
                ),
            ],
            $validator->messages()->all(),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_validation_rules_email_validation_test(
): Awaitable<void> {
    await (new EmailValidationTest())->run();
}
