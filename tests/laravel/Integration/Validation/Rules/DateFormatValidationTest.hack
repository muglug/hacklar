namespace Hacklar\Test\Laravel\Integration\Validation\Rules;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Validation\Validator;

/**
 * Port of laravel/framework tests/Integration/Validation/Rules/DateFormatValidationTest.php.
 *
 * Validator::make() is a Validator with the default translator, and the
 * TestWith rows are a data provider. The default timezone is restored
 * after each run.
 */
final class DateFormatValidationTest extends TestCase {
    public function timezones(): vec<(string)> {
        return vec[tuple('UTC'), tuple('Europe/Amsterdam')];
    }

    <<DataProvider('timezones')>>
    public function test_it_can_validate_regardless_of_timezone(
        string $timezone,
    ): void {
        $previous = \date_default_timezone_get();
        \date_default_timezone_set($timezone);
        try {
            $validator = new Validator(
                null,
                dict['date' => '2025-03-30 02:00:00'],
                dict['date' => 'date_format:Y-m-d H:i:s'],
            );

            self::assertTrue($validator->passes());
            self::assertEmpty($validator->errors()->all());
        } finally {
            \date_default_timezone_set($previous);
        }
    }
}

<<__EntryPoint>>
async function laravel_integration_validation_rules_date_format_validation_test(
): Awaitable<void> {
    await (new DateFormatValidationTest())->run();
}
