namespace Hacklar\Test\Laravel\Validation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, Validator};
use type Illuminate\Validation\Rules\ProhibitedUnless;

/**
 * Port of laravel/framework tests/Validation/ValidationProhibitedUnlessRuleTest.php.
 *
 * Left out: testInvalidConditionThrows, as ProhibitedUnless's
 * RuleCondition type rejects non-boolean, non-closure conditions
 * statically.
 */
final class ValidationProhibitedUnlessRuleTest extends TestCase {
    private Translator $translator;

    public function __construct() {
        $this->translator = new Translator(new ArrayLoader(), 'en');
    }

    <<__Override>>
    protected function setUp(): void {
        $this->translator = new Translator(new ArrayLoader(), 'en');
    }

    public function testInstanceOf(): void {
        self::assertInstanceOf(
            ProhibitedUnless::class,
            Rule::prohibitedUnless(true),
        );
    }

    public function testBooleanConditionTrue(): void {
        $rule = Rule::prohibitedUnless(true);
        self::assertSame('', $rule->__toString());
    }

    public function testBooleanConditionFalse(): void {
        $rule = Rule::prohibitedUnless(false);
        self::assertSame('prohibited', $rule->__toString());
    }

    public function testClosureConditionTrue(): void {
        $rule = Rule::prohibitedUnless(() ==> true);
        self::assertSame('', $rule->__toString());
    }

    public function testClosureConditionFalse(): void {
        $rule = Rule::prohibitedUnless(() ==> false);
        self::assertSame('prohibited', $rule->__toString());
    }

    public function testFieldIsProhibitedWhenConditionFalse(): void {
        $validator = new Validator(
            $this->translator,
            dict['name' => 'Taylor', 'secret' => 'value'],
            dict[
                'name' => 'required|string',
                'secret' => vec[Rule::prohibitedUnless(false)],
            ],
        );

        self::assertTrue($validator->fails());
    }

    public function testFieldIsAllowedWhenConditionTrue(): void {
        $validator = new Validator(
            $this->translator,
            dict['name' => 'Taylor', 'secret' => 'value'],
            dict[
                'name' => 'required|string',
                'secret' => vec[Rule::prohibitedUnless(true)],
            ],
        );

        self::assertTrue($validator->passes());
    }
}

<<__EntryPoint>>
async function laravel_validation_prohibited_unless_rule_test(
): Awaitable<void> {
    await (new ValidationProhibitedUnlessRuleTest())->run();
}
