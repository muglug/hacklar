namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\Validator;
use type Illuminate\Validation\Rules\ProhibitedIf;

/**
 * Port of laravel/framework tests/Validation/ValidationProhibitedIfTest.php.
 *
 * Left out: testItRejectsNonCallableNonBooleanArguments (int, float,
 * string and object conditions), as ProhibitedIf's RuleCondition type
 * rejects them statically; and testItThrowsExceptionIfRuleIsNotSerializable,
 * which relies on PHP refusing to serialize closures.
 */
final class ValidationProhibitedIfTest extends TestCase {
    public function testItReturnsStringVersionOfRuleWhenCast(): void {
        $rule = new ProhibitedIf(() ==> true);

        self::assertSame('prohibited', $rule->__toString());

        $rule = new ProhibitedIf(() ==> false);

        self::assertSame('', $rule->__toString());

        $rule = new ProhibitedIf(true);

        self::assertSame('prohibited', $rule->__toString());

        $rule = new ProhibitedIf(false);

        self::assertSame('', $rule->__toString());
    }

    public function testItAcceptsCallableAndBooleanArguments(): void {
        new ProhibitedIf(false);
        new ProhibitedIf(true);
        new ProhibitedIf(() ==> true);

        self::assertTrue(true);
    }

    public function testProhibitedIfRuleValidation(): void {
        $trans = new Translator(new ArrayLoader(), 'en');

        $rule = new ProhibitedIf(true);

        $v = new Validator($trans, dict['y' => 'foo'], dict['x' => $rule]);
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['y' => 'foo'],
            dict['x' => $rule->__toString()],
        );
        self::assertTrue($v->passes());

        $v = new Validator($trans, dict['y' => 'foo'], dict['x' => vec[$rule]]);
        self::assertTrue($v->passes());

        $v = new Validator(
            $trans,
            dict['x' => 'foo'],
            dict['x' => vec['string', $rule]],
        );
        self::assertTrue($v->fails());

        $rule = new ProhibitedIf(false);

        $v = new Validator(
            $trans,
            dict['x' => 'foo'],
            dict['x' => vec['string', $rule]],
        );
        self::assertTrue($v->passes());
    }
}

<<__EntryPoint>>
async function laravel_validation_prohibited_if_test(): Awaitable<void> {
    await (new ValidationProhibitedIfTest())->run();
}
