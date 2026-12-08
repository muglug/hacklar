namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\Validator;
use type Illuminate\Validation\Rules\RequiredIf;

/**
 * Port of laravel/framework tests/Validation/ValidationRequiredIfTest.php.
 *
 * Left out: testItOnlyCallableAndBooleanAreAcceptableArgumentsOfTheRule,
 * as RequiredIf's RuleCondition type rejects non-boolean, non-closure
 * conditions statically; and testItReturnedRuleIsNotSerializable, which
 * relies on PHP refusing to serialize closures.
 */
final class ValidationRequiredIfTest extends TestCase {
    public function testItClosureReturnsFormatsAStringVersionOfTheRule(): void {
        $rule = new RequiredIf(() ==> true);

        self::assertSame('required', $rule->__toString());

        $rule = new RequiredIf(() ==> false);

        self::assertSame('', $rule->__toString());

        $rule = new RequiredIf(true);

        self::assertSame('required', $rule->__toString());

        $rule = new RequiredIf(false);

        self::assertSame('', $rule->__toString());
    }

    public function testRequiredIfRuleValidation(): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $rule = new RequiredIf(true);

        $v = new Validator($trans, dict['x' => 'foo'], dict['x' => $rule]);
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['x' => ''],
            dict['x' => $rule->__toString()],
        );
        self::assertTrue($v->fails());

        $v = new Validator($trans, dict['x' => 'foo'], dict['x' => vec[$rule]]);
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['x' => 'foo'],
            dict['x' => vec['string', $rule]],
        );
        self::assertTrue($v->passes());

        $rule = new RequiredIf(false);

        $v = new Validator(
            $trans,
            dict['x' => 'foo'],
            dict['x' => vec['string', $rule]],
        );
        self::assertTrue($v->passes());

        $rule = new RequiredIf(null);

        $v = new Validator(
            $trans,
            dict['x' => 'foo'],
            dict['x' => vec['string', $rule]],
        );
        self::assertTrue($v->passes());
    }
}

<<__EntryPoint>>
async function laravel_validation_required_if_test(): Awaitable<void> {
    await (new ValidationRequiredIfTest())->run();
}
