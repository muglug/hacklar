namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\Validator;

/**
 * Port of laravel/framework tests/Validation/ValidationInArrayRuleTest.php.
 *
 * The #[TestWith] rows become a data provider.
 */
final class ValidationInArrayRuleTest extends TestCase {
    public function strictComparisonValues(): vec<vec<mixed>> {
        return vec[
            vec['0e123456789', '0', false],
            vec['1e0', '1', false],
            vec[1, '1', false],
            vec['1', 1, false],
            vec[1, 1, true],
            vec['1', '1', true],
        ];
    }

    <<DataProvider('strictComparisonValues')>>
    public function testInArrayRuleUsesStrictComparison(
        mixed $value,
        mixed $otherValue,
        bool $expectation,
    ): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $v = new Validator(
            $trans,
            dict['value' => $value, 'other' => vec[$otherValue]],
            dict['value' => 'in_array:other.*'],
        );

        self::assertSame($expectation, $v->passes());
    }
}

<<__EntryPoint>>
async function laravel_validation_in_array_rule_test(): Awaitable<void> {
    await (new ValidationInArrayRuleTest())->run();
}
